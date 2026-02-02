# Setup Guide

## Overview

This guide walks through provisioning AWS infrastructure, configuring Unity Catalog, and deploying Databricks resources for the lakehouse platform.

## Prerequisites

- AWS CLI configured with access to the target account
- Databricks workspace URL and PAT token
- jq installed
- Python 3.8+

## 1) Configure Environment Variables

Set the Databricks CLI environment variables:

```bash
export DATABRICKS_HOST="https://<your-workspace-host>"
export DATABRICKS_TOKEN="<your-pat-token>"
```

## 2) Deploy Infrastructure

Run the CloudFormation deployment:

```bash
./scripts/deploy-infrastructure.sh --environment dev --region us-east-1
```

This creates:
- VPC, subnets, security groups
- Cross-account IAM roles
- S3 buckets (Bronze/Silver/Gold/Unstructured/Iceberg)
- Lambda metadata processor + DynamoDB table

## 3) Configure Unity Catalog

```bash
./scripts/setup-unity-catalog.sh
```

This creates:
- Metastore and storage credentials
- External locations
- Catalogs and schemas
- RBAC groups and grants

## 4) Deploy Databricks Resources

```bash
./scripts/deploy-databricks-resources.sh
```

This creates:
- Cluster policies
- Workflows (Redshift extract, Iceberg→Delta, Unstructured pipeline)
- SQL Warehouses
- Secret scopes

## 5) Set Up Monitoring

```bash
./scripts/setup-monitoring.sh
```

This creates:
- CloudWatch dashboards and alarms
- SNS notifications
- Log insights queries
- Monitoring documentation

## 6) Validate

Check the generated info files:
- deployment-info.json
- unity-catalog-info.json
- databricks-resources-info.json
- monitoring-info.json

## Cleanup

To remove all infrastructure:

```bash
./scripts/cleanup.sh
```

> Warning: Cleanup deletes all stacks and data lake buckets.
