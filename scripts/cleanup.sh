#!/bin/bash

###############################################################################
# Cleanup Script - Destroys all Databricks Lakehouse infrastructure
###############################################################################

set -e

RED='\033[0;31m'
YELLOW='\033[1;33m'
GREEN='\033[0;32m'
NC='\033[0m'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
DEPLOYMENT_INFO="${PROJECT_ROOT}/deployment-info.json"

log_warning() { echo -e "${YELLOW}[WARNING]${NC} $1"; }
log_error() { echo -e "${RED}[ERROR]${NC} $1"; }
log_success() { echo -e "${GREEN}[SUCCESS]${NC} $1"; }

if [ ! -f "$DEPLOYMENT_INFO" ]; then
    log_error "deployment-info.json not found. Nothing to clean up."
    exit 1
fi

ENV=$(jq -r '.environment' "$DEPLOYMENT_INFO")
REGION=$(jq -r '.region' "$DEPLOYMENT_INFO")
PROJECT_NAME="databricks-lakehouse"

echo ""
log_warning "================================================================="
log_warning "WARNING: This will DELETE ALL Databricks infrastructure!"
log_warning "================================================================="
echo ""
echo "Environment: $ENV"
echo "Region: $REGION"
echo ""
log_warning "This action CANNOT be undone!"
echo ""

read -p "Type 'DELETE' to confirm: " confirm
if [ "$confirm" != "DELETE" ]; then
    log_error "Cleanup cancelled"
    exit 0
fi

echo ""
read -p "Type the environment name '$ENV' to double-confirm: " confirm2
if [ "$confirm2" != "$ENV" ]; then
    log_error "Cleanup cancelled"
    exit 0
fi

echo ""
log_warning "Deleting CloudFormation stacks..."

# Delete stacks in reverse order
stacks=(
    "${PROJECT_NAME}-datalake-${ENV}"
    "${PROJECT_NAME}-iam-${ENV}"
    "${PROJECT_NAME}-networking-${ENV}"
)

for stack in "${stacks[@]}"; do
    echo "Deleting stack: $stack"
    aws cloudformation delete-stack \
        --stack-name "$stack" \
        --region "$REGION" 2>/dev/null || true
done

log_warning "Waiting for stacks to delete..."
for stack in "${stacks[@]}"; do
    aws cloudformation wait stack-delete-complete \
        --stack-name "$stack" \
        --region "$REGION" 2>/dev/null || true
done

log_success "All stacks deleted"

# Clean up local files
rm -f "${PROJECT_ROOT}/deployment-info.json"
rm -f "${PROJECT_ROOT}/unity-catalog-info.json"
rm -f "${PROJECT_ROOT}/databricks-resources-info.json"
rm -f "${PROJECT_ROOT}/monitoring-info.json"

log_success "Cleanup complete!"
