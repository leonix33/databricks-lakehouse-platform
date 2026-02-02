#!/bin/bash

###############################################################################
# Databricks Lakehouse Platform - CloudFormation Deployment Script
# Deploys complete infrastructure using AWS CloudFormation
###############################################################################

set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
CFN_DIR="${PROJECT_ROOT}/cloudformation"

# Default values
ENVIRONMENT="${ENVIRONMENT:-dev}"
AWS_REGION="${AWS_REGION:-us-east-1}"
PROJECT_NAME="databricks-lakehouse"

###############################################################################
# Helper Functions
###############################################################################

log_info() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

log_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $1"
}

log_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

check_prerequisites() {
    log_info "Checking prerequisites..."
    
    # Check AWS CLI
    if ! command -v aws &> /dev/null; then
        log_error "AWS CLI not found. Please install it first."
        exit 1
    fi
    
    # Check AWS credentials
    if ! aws sts get-caller-identity &> /dev/null; then
        log_error "AWS credentials not configured. Run 'aws configure'"
        exit 1
    fi
    
    # Check jq
    if ! command -v jq &> /dev/null; then
        log_warning "jq not found. Installing jq for JSON parsing..."
        if [[ "$OSTYPE" == "darwin"* ]]; then
            brew install jq
        else
            log_error "Please install jq manually"
            exit 1
        fi
    fi
    
    log_success "All prerequisites met"
}

get_account_id() {
    aws sts get-caller-identity --query Account --output text
}

create_deployment_bucket() {
    local account_id=$(get_account_id)
    local bucket_name="databricks-cfn-templates-${account_id}"
    
    log_info "Creating deployment bucket: ${bucket_name}"
    
    if aws s3 ls "s3://${bucket_name}" 2>&1 | grep -q 'NoSuchBucket'; then
        aws s3 mb "s3://${bucket_name}" --region "${AWS_REGION}"
        
        # Enable versioning
        aws s3api put-bucket-versioning \
            --bucket "${bucket_name}" \
            --versioning-configuration Status=Enabled
        
        # Enable encryption
        aws s3api put-bucket-encryption \
            --bucket "${bucket_name}" \
            --server-side-encryption-configuration '{
                "Rules": [{
                    "ApplyServerSideEncryptionByDefault": {
                        "SSEAlgorithm": "AES256"
                    }
                }]
            }'
        
        log_success "Deployment bucket created: ${bucket_name}"
    else
        log_info "Deployment bucket already exists: ${bucket_name}"
    fi
    
    echo "${bucket_name}"
}

upload_templates() {
    local bucket_name=$1
    
    log_info "Uploading CloudFormation templates to S3..."
    
    aws s3 sync "${CFN_DIR}" "s3://${bucket_name}/templates/" \
        --exclude "*" \
        --include "*.yaml" \
        --delete
    
    log_success "Templates uploaded successfully"
}

deploy_stack() {
    local stack_name=$1
    local template_file=$2
    local parameters=$3
    
    log_info "Deploying stack: ${stack_name}"
    
    # Check if stack exists
    if aws cloudformation describe-stacks --stack-name "${stack_name}" &> /dev/null; then
        log_info "Stack exists. Updating..."
        operation="update-stack"
    else
        log_info "Stack does not exist. Creating..."
        operation="create-stack"
    fi
    
    # Deploy/Update stack
    aws cloudformation "${operation}" \
        --stack-name "${stack_name}" \
        --template-body "file://${template_file}" \
        --parameters "${parameters}" \
        --capabilities CAPABILITY_NAMED_IAM \
        --region "${AWS_REGION}" \
        --tags \
            Key=Project,Value="${PROJECT_NAME}" \
            Key=Environment,Value="${ENVIRONMENT}" \
            Key=ManagedBy,Value=CloudFormation \
        || {
            if [[ "$operation" == "update-stack" ]]; then
                log_warning "No updates to perform or stack update failed"
                return 0
            else
                log_error "Stack creation failed"
                return 1
            fi
        }
    
    # Wait for stack operation to complete
    log_info "Waiting for stack operation to complete..."
    
    if [[ "$operation" == "create-stack" ]]; then
        aws cloudformation wait stack-create-complete \
            --stack-name "${stack_name}" \
            --region "${AWS_REGION}"
    else
        aws cloudformation wait stack-update-complete \
            --stack-name "${stack_name}" \
            --region "${AWS_REGION}" 2>/dev/null || true
    fi
    
    # Check stack status
    local stack_status=$(aws cloudformation describe-stacks \
        --stack-name "${stack_name}" \
        --query 'Stacks[0].StackStatus' \
        --output text)
    
    if [[ "$stack_status" == *"COMPLETE"* ]]; then
        log_success "Stack ${stack_name} deployed successfully"
        return 0
    else
        log_error "Stack ${stack_name} deployment failed with status: ${stack_status}"
        return 1
    fi
}

get_stack_outputs() {
    local stack_name=$1
    
    aws cloudformation describe-stacks \
        --stack-name "${stack_name}" \
        --query 'Stacks[0].Outputs' \
        --output json
}

###############################################################################
# Main Deployment Flow
###############################################################################

main() {
    log_info "Starting Databricks Lakehouse Platform Deployment"
    log_info "Environment: ${ENVIRONMENT}"
    log_info "Region: ${AWS_REGION}"
    echo ""
    
    # Check prerequisites
    check_prerequisites
    
    # Get account info
    local account_id=$(get_account_id)
    log_info "AWS Account ID: ${account_id}"
    
    # Prompt for required parameters
    read -p "Enter Databricks Account ID: " databricks_account_id
    read -p "Enter Gov Account ID (or press Enter for same account): " gov_account_id
    gov_account_id=${gov_account_id:-$account_id}
    
    read -p "Enter Gov S3 Bucket Name (base-house): " gov_bucket
    read -p "Enter Commercial S3 Bucket Name: " commercial_bucket
    
    read -p "Enter allowed IP range for workspace access (default 0.0.0.0/0): " allowed_ip
    allowed_ip=${allowed_ip:-0.0.0.0/0}
    
    echo ""
    log_info "Configuration Summary:"
    echo "  Databricks Account: ${databricks_account_id}"
    echo "  Gov Account: ${gov_account_id}"
    echo "  Gov Bucket: ${gov_bucket}"
    echo "  Commercial Bucket: ${commercial_bucket}"
    echo "  Allowed IP: ${allowed_ip}"
    echo ""
    
    read -p "Proceed with deployment? (yes/no): " confirm
    if [[ "$confirm" != "yes" ]]; then
        log_warning "Deployment cancelled"
        exit 0
    fi
    
    # Create deployment bucket
    deployment_bucket=$(create_deployment_bucket)
    
    # Upload templates
    upload_templates "${deployment_bucket}"
    
    # Deploy networking stack
    log_info "Step 1/3: Deploying networking and workspace infrastructure..."
    deploy_stack \
        "${PROJECT_NAME}-networking-${ENVIRONMENT}" \
        "${CFN_DIR}/databricks-workspaces.yaml" \
        "ParameterKey=Environment,ParameterValue=${ENVIRONMENT} \
         ParameterKey=DatabricksAccountId,ParameterValue=${databricks_account_id} \
         ParameterKey=AllowedIPRange,ParameterValue=${allowed_ip}"
    
    # Get networking outputs
    networking_outputs=$(get_stack_outputs "${PROJECT_NAME}-networking-${ENVIRONMENT}")
    log_info "Networking stack outputs:"
    echo "${networking_outputs}" | jq '.'
    
    # Deploy IAM stack
    log_info "Step 2/3: Deploying cross-account IAM roles..."
    deploy_stack \
        "${PROJECT_NAME}-iam-${ENVIRONMENT}" \
        "${CFN_DIR}/cross-account-iam.yaml" \
        "ParameterKey=GovAccountId,ParameterValue=${gov_account_id} \
         ParameterKey=CommercialAccountId,ParameterValue=${account_id} \
         ParameterKey=GovS3BucketName,ParameterValue=${gov_bucket} \
         ParameterKey=CommercialS3BucketName,ParameterValue=${commercial_bucket}"
    
    # Get IAM outputs
    iam_outputs=$(get_stack_outputs "${PROJECT_NAME}-iam-${ENVIRONMENT}")
    log_info "IAM stack outputs:"
    echo "${iam_outputs}" | jq '.'
    
    # Deploy data lake stack
    log_info "Step 3/3: Deploying data lake S3 buckets..."
    deploy_stack \
        "${PROJECT_NAME}-datalake-${ENVIRONMENT}" \
        "${CFN_DIR}/data-lake-buckets.yaml" \
        "ParameterKey=Environment,ParameterValue=${ENVIRONMENT} \
         ParameterKey=ProjectName,ParameterValue=${PROJECT_NAME} \
         ParameterKey=EnableVersioning,ParameterValue=true"
    
    # Get data lake outputs
    datalake_outputs=$(get_stack_outputs "${PROJECT_NAME}-datalake-${ENVIRONMENT}")
    log_info "Data Lake stack outputs:"
    echo "${datalake_outputs}" | jq '.'
    
    # Save deployment information
    cat > "${PROJECT_ROOT}/deployment-info.json" <<EOF
{
  "deployment_timestamp": "$(date -u +"%Y-%m-%dT%H:%M:%SZ")",
  "environment": "${ENVIRONMENT}",
  "region": "${AWS_REGION}",
  "account_id": "${account_id}",
  "stacks": {
    "networking": "${PROJECT_NAME}-networking-${ENVIRONMENT}",
    "iam": "${PROJECT_NAME}-iam-${ENVIRONMENT}",
    "datalake": "${PROJECT_NAME}-datalake-${ENVIRONMENT}"
  },
  "outputs": {
    "networking": ${networking_outputs},
    "iam": ${iam_outputs},
    "datalake": ${datalake_outputs}
  }
}
EOF
    
    log_success "Deployment information saved to deployment-info.json"
    
    echo ""
    log_success "==================================================================="
    log_success "Databricks Lakehouse Platform deployed successfully!"
    log_success "==================================================================="
    echo ""
    log_info "Next Steps:"
    echo "  1. Configure Unity Catalog: ./scripts/setup-unity-catalog.sh"
    echo "  2. Deploy Databricks resources: ./scripts/deploy-databricks-resources.sh"
    echo "  3. Set up monitoring: ./scripts/setup-monitoring.sh"
    echo ""
    log_info "For cleanup: ./scripts/cleanup.sh"
}

# Handle script arguments
while [[ $# -gt 0 ]]; do
    case $1 in
        --environment|-e)
            ENVIRONMENT="$2"
            shift 2
            ;;
        --region|-r)
            AWS_REGION="$2"
            shift 2
            ;;
        --help|-h)
            echo "Usage: $0 [OPTIONS]"
            echo ""
            echo "Options:"
            echo "  -e, --environment ENV    Environment (dev|prod, default: dev)"
            echo "  -r, --region REGION      AWS region (default: us-east-1)"
            echo "  -h, --help              Show this help message"
            exit 0
            ;;
        *)
            log_error "Unknown option: $1"
            exit 1
            ;;
    esac
done

# Run main deployment
main
