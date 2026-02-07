# Enterprise Databricks Lakehouse Platform — Full Architecture Specification

## 1) Executive Summary

This platform is a CloudFormation‑first, multi‑account AWS lakehouse architecture with Databricks as the governed compute layer. It solves:
- Lambda timeouts on large Redshift extracts
- S3 Metadata Service table API limitations
- Cross‑account access complexity
- Governance fragmentation across Glue/Lake Formation

The design keeps S3 as the system of record, uses Unity Catalog for centralized governance, and standardizes data movement through a Medallion architecture with Iceberg for interchange and Delta for optimized analytics.

## 1.1) SME Quick Brief (Talk Track)

- **Why this architecture**: It preserves existing AWS investments while adding Databricks as the governed compute layer.
- **Primary problems solved**: Lambda timeouts, S3 Metadata Service limitations, and governance fragmentation.
- **Key decisions**: CloudFormation for AWS IaC, Unity Catalog for governance, Iceberg → Delta pattern for performance.
- **Operational outcome**: Faster onboarding, consistent access control, and scalable analytics.

## 2) Scope and Objectives

### Objectives
- Provide production‑ready, automated AWS infrastructure for a Databricks lakehouse
- Enable cross‑account data access (Gov → Commercial)
- Centralize governance with Unity Catalog
- Replace Lambda extraction with Databricks workflows
- Support both structured and unstructured data
- Provide monitoring, alerting, and cost visibility

### Out of Scope (initially)
- Real‑time streaming ingestion (can be added later)
- Self‑service data marketplace UI
- Full CI/CD for Databricks notebooks (planned)

## 3) High‑Level Architecture

### Accounts
- **Gov Account**: Source systems (Redshift, Gov S3 buckets)
- **Commercial Account**: Databricks, lakehouse S3 buckets, governance controls

### Core Components
- **CloudFormation**: Infrastructure provisioning
- **S3**: Bronze/Silver/Gold/Unstructured/Iceberg buckets
- **Lambda + DynamoDB**: Metadata extraction and indexing
- **Databricks**: Workflows, Unity Catalog, SQL Warehouses
- **IAM**: Cross‑account roles and least‑privilege access

### Control Plane vs Data Plane
- **Control Plane**: CloudFormation stacks, IAM roles, Unity Catalog metastore, policies
- **Data Plane**: S3 buckets, Databricks compute, workflow clusters, job output tables

## 4) Data Flow (Structured)

1. **Gov Redshift → Bronze**
   - Databricks Workflow reads via JDBC in parallel batches
   - Writes raw Parquet/Delta to Bronze bucket
  - Validates schema drift and row counts

2. **Bronze → Silver**
   - Standard cleaning, schema normalization, validation checks
   - Outputs Delta in Silver bucket
  - Adds quality metrics for nulls/duplicates

3. **Silver → Gold**
   - Business‑ready aggregates, curated marts
   - Optimized Delta tables (OPTIMIZE + Z‑Order)
  - SLA tables and feature-ready marts

## 5) Data Flow (Unstructured)

1. Files land in **Unstructured S3 bucket**
2. S3 event triggers **Lambda metadata processor**
3. Metadata stored in **DynamoDB** with TTL + streams
4. Databricks workflow consumes metadata, extracts text and features
5. Results stored in **Silver/Gold** tables

### S3 Metadata Service Workaround
- **Problem**: Lake Formation managed tables not accessible via Databricks API
- **Resolution**: Athena UNLOAD snapshots → S3 → Glue Catalog → Unity Catalog external tables

## 6) Governance and Catalog Design

### Unity Catalog
- **Metastore**: Single global metastore per environment
- **Catalogs**:
  - `gov_raw` (read‑only)
  - `commercial_raw`
  - `commercial_silver`
  - `commercial_gold`
- **Schemas**:
  - `gov_raw.redshift`
  - `commercial_raw.iceberg`
  - `commercial_silver.validated`
  - `commercial_gold.analytics`
  - `commercial_gold.ml_features`

### External Locations
- Bronze, Silver, Gold, Unstructured, Iceberg buckets mapped via storage credentials

### RBAC Groups
- `metastore-admins` (full control)
- `data-engineers` (create/modify Silver/Gold)
- `data-analysts` (read Gold analytics)
- `data-scientists` (read/write ML features)

## 7) Format Strategy

- **Iceberg**: Interchange format for AWS compatibility
- **Delta**: Optimized analytics format (ACID, performance)
- **Pattern**: Read Iceberg → Write Delta

## 8) Infrastructure (CloudFormation)

### Templates
- **databricks-workspaces.yaml**
  - VPC, subnets, NAT, IGW
  - Security groups
  - Workspace IAM role and instance profile
  - Root S3 bucket for DBFS

- **cross-account-iam.yaml**
  - Gov → Commercial cross‑account role
  - Unity Catalog metastore role
  - External location role
  - Glue/Lake Formation access

- **data-lake-buckets.yaml**
  - Bronze/Silver/Gold/Unstructured/Iceberg buckets
  - Lifecycle policies
  - Lambda metadata processor
  - DynamoDB metadata table

- **master-stack.yaml**
  - Orchestrates nested stacks
  - Exports outputs for scripts

## 8.1) Security Groups and Network
- Public subnets for NAT and egress
- Private subnets for workspace compute
- Restrictive security group rules
- Optional KMS encryption for prod

## 9) Automation Scripts

- **deploy-infrastructure.sh**
  - Deploys CloudFormation stacks
  - Saves outputs to deployment-info.json

- **setup-unity-catalog.sh**
  - Creates metastore, storage credentials, locations
  - Sets catalogs, schemas, groups, grants

- **deploy-databricks-resources.sh**
  - Creates cluster policies
  - Deploys workflows
  - Creates SQL warehouses

- **setup-monitoring.sh**
  - CloudWatch dashboards/alarms
  - SNS alerting
  - Monitoring docs generation

## 9.1) Workflow Design (Details)

### Redshift Extractor
- Uses JDBC batching per schema
- Parallel tasks per table group
- Retries on transient failures
- Writes to Bronze with ingestion timestamps

### Iceberg → Delta
- Reads Iceberg tables from external locations
- Writes Delta to Silver
- Runs OPTIMIZE + vacuum policy

### Unstructured Pipeline
- Reads metadata from DynamoDB
- Extracts text (PDF/DOCX)
- Stores features into Silver/Gold

## 10) Observability

- **CloudWatch Dashboards**: S3 usage, Lambda errors, logs
- **SNS Alerts**: Critical notifications
- **Databricks**: Job run status + system tables

## 10.1) Monitoring KPIs
- Pipeline latency (end‑to‑end)
- Job failure rate
- S3 growth rate
- Cost per workload (tags)

## 11) Security Model

- Least‑privilege IAM for all roles
- Cross‑account trust with external ID
- S3 bucket policies scoped to roles
- Optional KMS encryption for production

## 11.1) IAM Trust Model
- Gov account role assumes Commercial external location role
- Unity Catalog uses metastore role for storage credentials
- Glue access scoped by catalog and database

## 12) Deployment Sequence

1. Run CloudFormation deployment
2. Configure Unity Catalog
3. Deploy Databricks resources
4. Set up monitoring

## 12.1) Rollback Strategy
- Use CloudFormation stack rollback
- Preserve S3 buckets if needed
- Detach metastore before teardown

## 13) Failure Modes and Recovery

- **Lambda timeouts**: Resolved by Databricks workflows
- **S3 Metadata access**: Resolved by Athena UNLOAD snapshot pattern
- **IAM misconfigurations**: Validate roles/locations via scripts

### Additional Failure Modes
- **Cross‑account access denied**: Validate trust policy + external ID
- **Metastore mismatch**: Re‑assign workspace metastore

## 14) Cost Controls

- Lifecycle rules for S3
- Auto‑termination policies
- Serverless SQL warehouses
- Tag‑based cost allocation

## 15) Issue‑to‑Solution Mapping (SME Ready)

| Issue | Root Cause | Resolution in this Project |
|------|------------|-----------------------------|
| Lambda timeouts on 681 tables | 55‑sec Lambda limit | Databricks workflows + parallel JDBC |
| S3 Metadata Service API restriction | Managed LF tables not accessible | Athena UNLOAD to S3 + Glue + UC |
| Cross‑account complexity | Separate Gov/Commercial accounts | Cross‑account IAM roles + UC external locations |
| Governance fragmentation | Glue/LF/manual ACLs | Unity Catalog single governance layer |
| Unstructured visibility gaps | No indexing | Lambda metadata → DynamoDB → UC tables |

## 15) SME Talking Points

- Governance first: Unity Catalog unifies access control and audit
- Separation of accounts preserves compliance while enabling analytics
- Iceberg preserves AWS ecosystem compatibility; Delta optimizes analytics
- CloudFormation ensures repeatable, auditable infrastructure
- Databricks workflows replace brittle Lambda for scale

## 16) Open Extensions (Future)

- GitHub Actions deployment pipeline
- Data quality framework and SLAs
- Real‑time ingestion (Kafka/CDC)
- Automated data catalog lineage dashboards
