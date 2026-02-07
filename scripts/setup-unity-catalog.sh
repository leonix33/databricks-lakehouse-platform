#!/bin/bash

###############################################################################
# Unity Catalog Setup Script
# Configures Unity Catalog metastore, catalogs, schemas, and permissions
###############################################################################

set -e

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"

# Load deployment info
DEPLOYMENT_INFO="${PROJECT_ROOT}/deployment-info.json"
DOMAIN_CONFIG="${SCRIPT_DIR}/domain-config.json"
ENVIRONMENT=$(jq -r '.environment' "$DEPLOYMENT_INFO")

log_info() { echo -e "${BLUE}[INFO]${NC} $1"; }
log_success() { echo -e "${GREEN}[SUCCESS]${NC} $1"; }
log_error() { echo -e "${RED}[ERROR]${NC} $1"; }

check_prerequisites() {
    log_info "Checking prerequisites..."
    
    if [ ! -f "$DEPLOYMENT_INFO" ]; then
        log_error "deployment-info.json not found. Run deploy-infrastructure.sh first"
        exit 1
    fi
    
    if ! command -v databricks &> /dev/null; then
        log_error "Databricks CLI not found. Installing..."
        pip install databricks-cli
    fi
    
    if [ -z "$DATABRICKS_HOST" ] || [ -z "$DATABRICKS_TOKEN" ]; then
        log_error "Please set DATABRICKS_HOST and DATABRICKS_TOKEN environment variables"
        exit 1
    fi
    
    log_success "Prerequisites met"
}

load_domain_config() {
    if [ -f "$DOMAIN_CONFIG" ]; then
        mapfile -t DOMAINS < <(jq -r '.domains[]' "$DOMAIN_CONFIG")
        SANDBOX_CATALOG=$(jq -r '.sandbox.catalog // "sandbox"' "$DOMAIN_CONFIG")
        SANDBOX_SCHEMA_PREFIX=$(jq -r '.sandbox.schema_prefix // "common_work"' "$DOMAIN_CONFIG")
    else
        DOMAINS=("core")
        SANDBOX_CATALOG="sandbox"
        SANDBOX_SCHEMA_PREFIX="common_work"
    fi
}

create_metastore() {
    log_info "Creating Unity Catalog metastore..."
    
    local metastore_role=$(jq -r '.outputs.iam[] | select(.OutputKey=="UnityCatalogMetastoreRoleArn") | .OutputValue' "$DEPLOYMENT_INFO")
    local bronze_bucket=$(jq -r '.outputs.datalake[] | select(.OutputKey=="BronzeBucketName") | .OutputValue' "$DEPLOYMENT_INFO")
    local region=$(jq -r '.region' "$DEPLOYMENT_INFO")
    local metastore_name="enterprise-metastore-$(jq -r '.environment' "$DEPLOYMENT_INFO")"
    
    cat > /tmp/metastore.json <<EOF
{
  "name": "${metastore_name}",
  "storage_root": "s3://${bronze_bucket}/unity-catalog",
  "region": "${region}"
}
EOF
    
    databricks unity-catalog metastores create --json @/tmp/metastore.json || {
        log_info "Metastore may already exist"
    }
    
    # Get metastore ID
    METASTORE_ID=$(databricks unity-catalog metastores list --output JSON | \
        jq -r ".metastores[] | select(.name==\"${metastore_name}\") | .metastore_id")
    
    if [ -z "$METASTORE_ID" ]; then
        log_error "Failed to create or find metastore"
        exit 1
    fi
    
    log_success "Metastore created/found: $METASTORE_ID"
    echo "$METASTORE_ID"
}

create_storage_credentials() {
    log_info "Creating storage credentials..."
    
    local metastore_role=$(jq -r '.outputs.iam[] | select(.OutputKey=="UnityCatalogMetastoreRoleArn") | .OutputValue' "$DEPLOYMENT_INFO")
    local external_role=$(jq -r '.outputs.iam[] | select(.OutputKey=="ExternalLocationRoleArn") | .OutputValue' "$DEPLOYMENT_INFO")
    
    # Gov storage credential
    cat > /tmp/gov-credential.json <<EOF
{
  "name": "gov_s3_credential",
  "comment": "Storage credential for Gov account S3 access",
  "aws_iam_role": {
    "role_arn": "${metastore_role}"
  },
  "read_only": true
}
EOF
    
    databricks unity-catalog storage-credentials create --json @/tmp/gov-credential.json || {
        log_info "Gov credential may already exist"
    }
    
    # Commercial storage credential
    cat > /tmp/commercial-credential.json <<EOF
{
  "name": "commercial_s3_credential",
  "comment": "Storage credential for Commercial account S3 access",
  "aws_iam_role": {
    "role_arn": "${external_role}"
  }
}
EOF
    
    databricks unity-catalog storage-credentials create --json @/tmp/commercial-credential.json || {
        log_info "Commercial credential may already exist"
    }
    
    log_success "Storage credentials created"
}

create_external_locations() {
    log_info "Creating external locations..."
    
    local bronze_bucket=$(jq -r '.outputs.datalake[] | select(.OutputKey=="BronzeBucketName") | .OutputValue' "$DEPLOYMENT_INFO")
    local silver_bucket=$(jq -r '.outputs.datalake[] | select(.OutputKey=="SilverBucketName") | .OutputValue' "$DEPLOYMENT_INFO")
    local gold_bucket=$(jq -r '.outputs.datalake[] | select(.OutputKey=="GoldBucketName") | .OutputValue' "$DEPLOYMENT_INFO")
    local unstructured_bucket=$(jq -r '.outputs.datalake[] | select(.OutputKey=="UnstructuredBucketName") | .OutputValue' "$DEPLOYMENT_INFO")
    
    # Bronze location
    cat > /tmp/bronze-location.json <<EOF
{
  "name": "bronze_layer",
  "url": "s3://${bronze_bucket}/",
  "credential_name": "commercial_s3_credential",
  "comment": "Bronze layer - raw data"
}
EOF
    databricks unity-catalog external-locations create --json @/tmp/bronze-location.json || true
    
    # Silver location
    cat > /tmp/silver-location.json <<EOF
{
  "name": "silver_layer",
  "url": "s3://${silver_bucket}/",
  "credential_name": "commercial_s3_credential",
  "comment": "Silver layer - cleaned data"
}
EOF
    databricks unity-catalog external-locations create --json @/tmp/silver-location.json || true
    
    # Gold location
    cat > /tmp/gold-location.json <<EOF
{
  "name": "gold_layer",
  "url": "s3://${gold_bucket}/",
  "credential_name": "commercial_s3_credential",
  "comment": "Gold layer - curated data"
}
EOF
    databricks unity-catalog external-locations create --json @/tmp/gold-location.json || true
    
    # Unstructured location
    cat > /tmp/unstructured-location.json <<EOF
{
  "name": "loch_ness_unstructured",
  "url": "s3://${unstructured_bucket}/",
  "credential_name": "commercial_s3_credential",
  "comment": "Unstructured data lake"
}
EOF
    databricks unity-catalog external-locations create --json @/tmp/unstructured-location.json || true
    
    log_success "External locations created"
}

create_catalogs() {
    log_info "Creating Unity Catalog catalogs..."
    
    # Gov Raw Catalog
    databricks unity-catalog catalogs create \
        --name gov_raw \
        --comment "Gov account raw data (read-only)" \
        --properties '{"purpose":"gov-data-source","read_only":"true"}' || true
    
    # Commercial Raw Catalog
    databricks unity-catalog catalogs create \
        --name commercial_raw \
        --comment "Commercial raw data (Iceberg tables)" \
        --properties '{"purpose":"commercial-raw-data"}' || true
    
    # Commercial Silver Catalog
    databricks unity-catalog catalogs create \
        --name commercial_silver \
        --comment "Commercial silver layer (cleaned, validated)" \
        --properties '{"purpose":"commercial-silver-data"}' || true
    
    # Commercial Gold Catalog
    databricks unity-catalog catalogs create \
        --name commercial_gold \
        --comment "Commercial gold layer (curated, business-ready)" \
        --properties '{"purpose":"commercial-gold-data"}' || true

    # Domain catalogs (optional)
    for domain in "${DOMAINS[@]}"; do
        databricks unity-catalog catalogs create \
            --name "${domain}_raw" \
            --comment "${domain} domain raw data" \
            --properties "{\"domain\":\"${domain}\",\"layer\":\"raw\"}" || true

        databricks unity-catalog catalogs create \
            --name "${domain}_silver" \
            --comment "${domain} domain silver data" \
            --properties "{\"domain\":\"${domain}\",\"layer\":\"silver\"}" || true

        databricks unity-catalog catalogs create \
            --name "${domain}_gold" \
            --comment "${domain} domain gold data" \
            --properties "{\"domain\":\"${domain}\",\"layer\":\"gold\"}" || true
    done
    
    log_success "Catalogs created"
}

create_schemas() {
    log_info "Creating schemas..."
    
    # Gov Raw schemas
    databricks unity-catalog schemas create \
        --catalog-name gov_raw \
        --name redshift \
        --comment "Tables synced from Gov Redshift" || true
    
    # Commercial Raw schemas
    databricks unity-catalog schemas create \
        --catalog-name commercial_raw \
        --name iceberg \
        --comment "Iceberg tables from Commercial storage" || true
    
    # Commercial Silver schemas
    databricks unity-catalog schemas create \
        --catalog-name commercial_silver \
        --name validated \
        --comment "Validated and cleaned data" || true
    
    # Commercial Gold schemas
    databricks unity-catalog schemas create \
        --catalog-name commercial_gold \
        --name analytics \
        --comment "Business analytics tables" || true
    
    databricks unity-catalog schemas create \
        --catalog-name commercial_gold \
        --name ml_features \
        --comment "ML feature tables" || true

    # Domain schemas (optional)
    for domain in "${DOMAINS[@]}"; do
        databricks unity-catalog schemas create \
            --catalog-name "${domain}_raw" \
            --name landing \
            --comment "${domain} landing zone" || true

        databricks unity-catalog schemas create \
            --catalog-name "${domain}_silver" \
            --name validated \
            --comment "${domain} validated data" || true

        databricks unity-catalog schemas create \
            --catalog-name "${domain}_gold" \
            --name analytics \
            --comment "${domain} analytics" || true

        databricks unity-catalog schemas create \
            --catalog-name "${domain}_gold" \
            --name ml_features \
            --comment "${domain} ML features" || true
    done
    
    log_success "Schemas created"
}

create_groups() {
    log_info "Creating user groups..."
    
    databricks groups create --group-name metastore-admins || true
    databricks groups create --group-name platform_admins || true
    databricks groups create --group-name platform_engineers || true
    databricks groups create --group-name bronze_readers || true

    for domain in "${DOMAINS[@]}"; do
        databricks groups create --group-name "${domain}_admins" || true
        databricks groups create --group-name "${domain}_writers" || true
        databricks groups create --group-name "${domain}_readers" || true
    done
    
    log_success "Groups created"
}

grant_permissions() {
    log_info "Granting permissions..."

    # Human users: read-only in domain catalogs
    for domain in "${DOMAINS[@]}"; do
        for group in "${domain}_admins" "${domain}_writers" "${domain}_readers"; do
            databricks unity-catalog grants update \
                --catalog "${domain}_raw" \
                --principal "$group" \
                --privilege USE_CATALOG || true

            databricks unity-catalog grants update \
                --catalog "${domain}_silver" \
                --principal "$group" \
                --privilege USE_CATALOG || true

            databricks unity-catalog grants update \
                --catalog "${domain}_gold" \
                --principal "$group" \
                --privilege USE_CATALOG || true

            databricks unity-catalog grants update \
                --schema "${domain}_raw.landing" \
                --principal "$group" \
                --privilege SELECT || true

            databricks unity-catalog grants update \
                --schema "${domain}_silver.validated" \
                --principal "$group" \
                --privilege SELECT || true

            databricks unity-catalog grants update \
                --schema "${domain}_gold.analytics" \
                --principal "$group" \
                --privilege SELECT || true
        done
    done

    # Shared read-only access to Bronze layer
    databricks unity-catalog grants update \
        --catalog commercial_raw \
        --principal bronze_readers \
        --privilege USE_CATALOG || true

    databricks unity-catalog grants update \
        --schema commercial_raw.iceberg \
        --principal bronze_readers \
        --privilege SELECT || true

    # Sandbox: human writes allowed
    local sandbox_catalog="${SANDBOX_CATALOG}_${ENVIRONMENT}"
    local sandbox_schema="${SANDBOX_SCHEMA_PREFIX}_${ENVIRONMENT}"

    databricks unity-catalog catalogs create \
        --name "$sandbox_catalog" \
        --comment "Sandbox catalog for ${ENVIRONMENT}" \
        --properties "{\"purpose\":\"sandbox\",\"ttl_days\":\"30\"}" || true

    databricks unity-catalog schemas create \
        --catalog-name "$sandbox_catalog" \
        --name "$sandbox_schema" \
        --comment "Common work area with 30-day cleanup" || true

    databricks unity-catalog grants update \
        --catalog "$sandbox_catalog" \
        --principal platform_engineers \
        --privilege USE_CATALOG || true

    databricks unity-catalog grants update \
        --schema "${sandbox_catalog}.${sandbox_schema}" \
        --principal platform_engineers \
        --privilege CREATE_TABLE || true

    for domain in "${DOMAINS[@]}"; do
        databricks unity-catalog grants update \
            --schema "${sandbox_catalog}.${sandbox_schema}" \
            --principal "${domain}_writers" \
            --privilege CREATE_TABLE || true
    done

    # SPNs: write access to domain catalogs
    if [ -f "$DOMAIN_CONFIG" ]; then
        mapfile -t SPN_DOMAINS < <(jq -r ".spns.${ENVIRONMENT} | keys[]" "$DOMAIN_CONFIG" 2>/dev/null || true)
        for domain in "${SPN_DOMAINS[@]}"; do
            mapfile -t SPNS < <(jq -r ".spns.${ENVIRONMENT}.${domain}[]" "$DOMAIN_CONFIG")
            for spn in "${SPNS[@]}"; do
                databricks unity-catalog grants update \
                    --catalog "${domain}_silver" \
                    --principal "$spn" \
                    --privilege CREATE_SCHEMA || true

                databricks unity-catalog grants update \
                    --schema "${domain}_silver.validated" \
                    --principal "$spn" \
                    --privilege CREATE_TABLE || true

                databricks unity-catalog grants update \
                    --schema "${domain}_gold.analytics" \
                    --principal "$spn" \
                    --privilege CREATE_TABLE || true

                databricks unity-catalog grants update \
                    --schema "${domain}_gold.ml_features" \
                    --principal "$spn" \
                    --privilege CREATE_TABLE || true
            done
        done
    fi
    
    log_success "Permissions granted"
}

validate_setup() {
    log_info "Validating Unity Catalog setup..."
    
    log_info "Listing catalogs:"
    databricks unity-catalog catalogs list
    
    log_info "Listing external locations:"
    databricks unity-catalog external-locations list
    
    log_info "Listing storage credentials:"
    databricks unity-catalog storage-credentials list
    
    log_success "Validation complete"
}

main() {
    log_info "Starting Unity Catalog Setup"
    echo ""
    
    check_prerequisites
    load_domain_config
    
    METASTORE_ID=$(create_metastore)
    create_storage_credentials
    create_external_locations
    create_catalogs
    create_schemas
    create_groups
    grant_permissions
    validate_setup
    
    # Save Unity Catalog info
    cat > "${PROJECT_ROOT}/unity-catalog-info.json" <<EOF
{
  "setup_timestamp": "$(date -u +"%Y-%m-%dT%H:%M:%SZ")",
  "metastore_id": "${METASTORE_ID}",
  "catalogs": ["gov_raw", "commercial_raw", "commercial_silver", "commercial_gold"],
  "groups": ["metastore-admins", "data-engineers", "data-analysts", "data-scientists"]
}
EOF
    
    echo ""
    log_success "==================================================================="
    log_success "Unity Catalog setup complete!"
    log_success "==================================================================="
    echo ""
    log_info "Unity Catalog info saved to unity-catalog-info.json"
    log_info "Next steps:"
    echo "  1. Deploy Databricks resources: ./scripts/deploy-databricks-resources.sh"
    echo "  2. Set up monitoring: ./scripts/setup-monitoring.sh"
}

main "$@"
