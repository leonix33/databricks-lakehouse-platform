#!/bin/bash

###############################################################################
# Deploy Databricks Resources Script
# Creates workflows, jobs, clusters, and SQL warehouses
###############################################################################

set -e

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
DEPLOYMENT_INFO="${PROJECT_ROOT}/deployment-info.json"

log_info() { echo -e "${BLUE}[INFO]${NC} $1"; }
log_success() { echo -e "${GREEN}[SUCCESS]${NC} $1"; }
log_error() { echo -e "${RED}[ERROR]${NC} $1"; }

check_prerequisites() {
    log_info "Checking prerequisites..."
    
    if [ ! -f "$DEPLOYMENT_INFO" ]; then
        log_error "deployment-info.json not found"
        exit 1
    fi
    
    if [ -z "$DATABRICKS_HOST" ] || [ -z "$DATABRICKS_TOKEN" ]; then
        log_error "Set DATABRICKS_HOST and DATABRICKS_TOKEN"
        exit 1
    fi
    
    log_success "Prerequisites met"
}

create_cluster_policy() {
    log_info "Creating cluster policies..."
    
    # Job Cluster Policy
    cat > /tmp/job-policy.json <<'EOF'
{
  "name": "job-cluster-policy",
  "definition": {
    "autotermination_minutes": {
      "type": "fixed",
      "value": 15,
      "hidden": true
    },
    "spark_version": {
      "type": "regex",
      "pattern": ".*-scala.*",
      "defaultValue": "13.3.x-scala2.12"
    },
    "node_type_id": {
      "type": "allowlist",
      "values": ["m5.large", "m5.xlarge", "m5.2xlarge"],
      "defaultValue": "m5.xlarge"
    },
    "autoscale.min_workers": {
      "type": "range",
      "minValue": 1,
      "maxValue": 5,
      "defaultValue": 2
    },
    "autoscale.max_workers": {
      "type": "range",
      "minValue": 2,
      "maxValue": 20,
      "defaultValue": 10
    }
  }
}
EOF
    
    databricks cluster-policies create --json @/tmp/job-policy.json || {
        log_info "Job policy may already exist"
    }
    
    log_success "Cluster policies created"
}

create_redshift_extractor_workflow() {
    log_info "Creating Redshift Extractor Workflow..."
    
    local bronze_bucket=$(jq -r '.outputs.datalake[] | select(.OutputKey=="BronzeBucketName") | .OutputValue' "$DEPLOYMENT_INFO")
    
    cat > /tmp/redshift-workflow.json <<EOF
{
  "name": "redshift-extractor-workflow",
  "tasks": [
    {
      "task_key": "extract_redshift_tables",
      "description": "Extract tables from Redshift to S3",
      "notebook_task": {
        "notebook_path": "/Workflows/redshift_extractor",
        "base_parameters": {
          "target_bucket": "${bronze_bucket}",
          "batch_size": "50"
        }
      },
      "new_cluster": {
        "spark_version": "13.3.x-scala2.12",
        "node_type_id": "m5.xlarge",
        "num_workers": 4,
        "spark_conf": {
          "spark.databricks.delta.preview.enabled": "true"
        }
      },
      "timeout_seconds": 7200,
      "max_retries": 2
    },
    {
      "task_key": "validate_extraction",
      "depends_on": [{"task_key": "extract_redshift_tables"}],
      "notebook_task": {
        "notebook_path": "/Workflows/validate_extraction",
        "base_parameters": {
          "source_bucket": "${bronze_bucket}"
        }
      },
      "new_cluster": {
        "spark_version": "13.3.x-scala2.12",
        "node_type_id": "m5.large",
        "num_workers": 2
      }
    }
  ],
  "schedule": {
    "quartz_cron_expression": "0 0 2 * * ?",
    "timezone_id": "America/New_York"
  },
  "max_concurrent_runs": 1,
  "email_notifications": {
    "on_failure": ["data-engineering@example.com"]
  }
}
EOF
    
    databricks jobs create --json @/tmp/redshift-workflow.json || {
        log_info "Workflow may already exist"
    }
    
    log_success "Redshift Extractor Workflow created"
}

create_iceberg_to_delta_workflow() {
    log_info "Creating Iceberg to Delta Conversion Workflow..."
    
    cat > /tmp/iceberg-delta-workflow.json <<'EOF'
{
  "name": "iceberg-to-delta-conversion",
  "tasks": [
    {
      "task_key": "convert_iceberg_tables",
      "description": "Convert Iceberg tables to Delta format",
      "notebook_task": {
        "notebook_path": "/Workflows/iceberg_to_delta",
        "base_parameters": {
          "source_catalog": "commercial_raw",
          "target_catalog": "commercial_silver"
        }
      },
      "new_cluster": {
        "spark_version": "13.3.x-scala2.12",
        "node_type_id": "m5.2xlarge",
        "num_workers": 8,
        "spark_conf": {
          "spark.databricks.delta.optimizeWrite.enabled": "true",
          "spark.databricks.delta.autoCompact.enabled": "true"
        }
      },
      "libraries": [
        {"pypi": {"package": "pyiceberg"}},
        {"maven": {"coordinates": "org.apache.iceberg:iceberg-spark-runtime-3.3_2.12:1.3.0"}}
      ]
    },
    {
      "task_key": "optimize_delta_tables",
      "depends_on": [{"task_key": "convert_iceberg_tables"}],
      "notebook_task": {
        "notebook_path": "/Workflows/optimize_delta"
      },
      "new_cluster": {
        "spark_version": "13.3.x-scala2.12",
        "node_type_id": "m5.xlarge",
        "num_workers": 4
      }
    }
  ],
  "schedule": {
    "quartz_cron_expression": "0 0 3 * * ?",
    "timezone_id": "America/New_York"
  }
}
EOF
    
    databricks jobs create --json @/tmp/iceberg-delta-workflow.json || {
        log_info "Workflow may already exist"
    }
    
    log_success "Iceberg to Delta Workflow created"
}

create_unstructured_data_pipeline() {
    log_info "Creating Unstructured Data Pipeline..."
    
    local unstructured_bucket=$(jq -r '.outputs.datalake[] | select(.OutputKey=="UnstructuredBucketName") | .OutputValue' "$DEPLOYMENT_INFO")
    
    cat > /tmp/unstructured-pipeline.json <<EOF
{
  "name": "unstructured-data-pipeline",
  "tasks": [
    {
      "task_key": "process_metadata",
      "description": "Process S3 metadata for unstructured files",
      "notebook_task": {
        "notebook_path": "/Workflows/process_unstructured_metadata",
        "base_parameters": {
          "source_bucket": "${unstructured_bucket}",
          "metadata_catalog": "commercial_silver",
          "metadata_schema": "unstructured_metadata"
        }
      },
      "new_cluster": {
        "spark_version": "13.3.x-scala2.12",
        "node_type_id": "m5.large",
        "num_workers": 2
      }
    },
    {
      "task_key": "extract_text_content",
      "depends_on": [{"task_key": "process_metadata"}],
      "notebook_task": {
        "notebook_path": "/Workflows/extract_text_from_files"
      },
      "new_cluster": {
        "spark_version": "13.3.x-scala2.12",
        "node_type_id": "m5.xlarge",
        "num_workers": 4
      },
      "libraries": [
        {"pypi": {"package": "PyPDF2"}},
        {"pypi": {"package": "python-docx"}},
        {"pypi": {"package": "pillow"}}
      ]
    }
  ],
  "schedule": {
    "quartz_cron_expression": "0 0 */4 * * ?",
    "timezone_id": "America/New_York"
  }
}
EOF
    
    databricks jobs create --json @/tmp/unstructured-pipeline.json || {
        log_info "Pipeline may already exist"
    }
    
    log_success "Unstructured Data Pipeline created"
}

create_sql_warehouses() {
    log_info "Creating SQL Warehouses..."
    
    # Analytics Warehouse
    cat > /tmp/analytics-warehouse.json <<'EOF'
{
  "name": "analytics-warehouse",
  "cluster_size": "2X-Small",
  "max_num_clusters": 1,
  "auto_stop_mins": 20,
  "tags": {
    "custom_tags": [
      {"key": "Environment", "value": "production"},
      {"key": "Workload", "value": "bi-analytics"}
    ]
  },
  "enable_photon": true,
  "enable_serverless_compute": true,
  "spot_instance_policy": "COST_OPTIMIZED"
}
EOF
    
    databricks sql create-warehouse --json @/tmp/analytics-warehouse.json || {
        log_info "Analytics warehouse may already exist"
    }
    
    # Data Exploration Warehouse
    cat > /tmp/exploration-warehouse.json <<'EOF'
{
  "name": "data-exploration-warehouse",
  "cluster_size": "X-Small",
  "max_num_clusters": 1,
  "auto_stop_mins": 10,
  "tags": {
    "custom_tags": [
      {"key": "Environment", "value": "dev"},
      {"key": "Workload", "value": "exploration"}
    ]
  },
  "enable_photon": true,
  "spot_instance_policy": "COST_OPTIMIZED"
}
EOF
    
    databricks sql create-warehouse --json @/tmp/exploration-warehouse.json || {
        log_info "Exploration warehouse may already exist"
    }
    
    log_success "SQL Warehouses created"
}

create_secrets() {
    log_info "Creating secret scopes..."
    
    databricks secrets create-scope --scope etl-secrets || {
        log_info "Secret scope may already exist"
    }
    
    # Prompt for secrets
    read -sp "Enter Redshift password: " redshift_password
    echo ""
    
    echo -n "$redshift_password" | databricks secrets put-secret \
        --scope etl-secrets \
        --key redshift-password \
        --string-value "$redshift_password" || true
    
    log_success "Secrets configured"
}

list_deployed_resources() {
    log_info "Listing deployed Databricks resources..."
    
    echo ""
    log_info "Jobs/Workflows:"
    databricks jobs list --output JSON | jq '.jobs[] | {job_id, name, created_time}'
    
    echo ""
    log_info "SQL Warehouses:"
    databricks sql list-warehouses --output JSON | jq '.warehouses[] | {id, name, state, cluster_size}'
    
    echo ""
    log_info "Cluster Policies:"
    databricks cluster-policies list --output JSON | jq '.policies[] | {policy_id, name}'
}

main() {
    log_info "Deploying Databricks Resources"
    echo ""
    
    check_prerequisites
    
    create_cluster_policy
    create_redshift_extractor_workflow
    create_iceberg_to_delta_workflow
    create_unstructured_data_pipeline
    create_sql_warehouses
    create_secrets
    
    list_deployed_resources
    
    # Save resource info
    cat > "${PROJECT_ROOT}/databricks-resources-info.json" <<EOF
{
  "deployment_timestamp": "$(date -u +"%Y-%m-%dT%H:%M:%SZ")",
  "workflows": [
    "redshift-extractor-workflow",
    "iceberg-to-delta-conversion",
    "unstructured-data-pipeline"
  ],
  "sql_warehouses": [
    "analytics-warehouse",
    "data-exploration-warehouse"
  ],
  "secret_scopes": ["etl-secrets"]
}
EOF
    
    echo ""
    log_success "==================================================================="
    log_success "Databricks resources deployed successfully!"
    log_success "==================================================================="
    echo ""
    log_info "Resource info saved to databricks-resources-info.json"
    log_info "Next step: ./scripts/setup-monitoring.sh"
}

main "$@"
