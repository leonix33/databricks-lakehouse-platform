# Enterprise Databricks Lakehouse Platform on AWS

A comprehensive, production-ready Databricks platform architecture designed for multi-account AWS environments with structured and unstructured data integration, Unity Catalog governance, and AI/ML readiness.

## Project Overview

This project demonstrates senior-level platform engineering expertise by designing and implementing a unified data lakehouse that:
- Integrates with existing AWS services (Redshift, S3, Glue, Athena)
- Provides centralized governance via Unity Catalog
- Supports both structured (Iceberg) and unstructured (files/documents) data
- Enables analytics and AI/ML workloads
- Maintains security and compliance across multi-account AWS architecture

## Architecture Principles

**Core Philosophy**: Databricks becomes the governed compute, transformation, and AI layer without replacing existing AWS ingestion pipelines.

- **AWS keeps doing**: Ingestion, account separation, CloudFormation, S3 as system of record
- **Databricks owns**: Governance, processing, analytics, ML/AI, cross-domain visibility

## Key Features

- **Unity Catalog Governance**: Centralized metastore for unified access control across all data
- **Multi-Account Integration**: Secure cross-account access between Gov and Commercial AWS accounts
- **Hybrid Format Strategy**: Iceberg for interchange, Delta Lake for optimization
- **Unstructured Data Support**: S3 Metadata Service integration via Athena snapshots
- **Pipeline Modernization**: Databricks Workflows replacing Lambda timeout limitations
- **CloudFormation IaC**: Automated workspace and infrastructure provisioning
- **Cost Optimization**: Cluster policies, auto-scaling, usage monitoring
- **AI/ML Ready**: Feature Store, MLflow integration, production ML pipelines

## Architecture Components

### 1. Control Plane (Governance First)
- Unity Catalog as single source of truth for permissions
- External locations to existing S3 buckets (no data movement)
- Catalog structure: `gov_raw`, `commercial_raw`, `commercial_silver`, `commercial_gold`

### 2. Compute Strategy
- **Serverless SQL Warehouses**: BI tools, analysts, ad-hoc queries
- **Standard Clusters**: Data engineering, batch processing
- **Single-User/ML Clusters**: AI experiments, feature engineering

### 3. Data Flow Architecture
```
Gov Redshift → S3 (base-house) → Unity Catalog (external) → Delta Lake (curated)
                                                          ↓
Unstructured (Box, files) → S3 → Metadata Service → Athena → Unity Catalog
                                                          ↓
                                              Databricks Analytics & AI
```

### 4. Format Strategy
- **Iceberg**: Exchange format, read-only, AWS service compatibility
- **Delta Lake**: Performance, ACID, time travel, AI/ML optimization
- **Pattern**: Read Iceberg → Transform → Write Delta

## Problem Solutions

### Lambda Timeout Issue (681 Tables)
**Problem**: Redshift extractor Lambda hitting 55-second timeout with large table counts

**Solution**: 
- Databricks Workflows with parallel JDBC reads
- No timeout limits
- Full Spark-level logging
- Auto-retry on failures

### S3 Metadata Service Limitation
**Problem**: AWS-managed Lake Formation tables inaccessible to Databricks via API

**Solution**:
- Athena UNLOAD to snapshot metadata
- Write to customer-owned S3
- Register in Glue Catalog
- Expose via Unity Catalog external tables

### Cross-Account Data Access
**Problem**: Complex IAM and permission management across Gov/Commercial accounts

**Solution**:
- Unity Catalog external locations with cross-account IAM roles
- Bucket policies for least-privilege access
- Centralized governance without data duplication

### Governance Fragmentation
**Problem**: Glue Catalog, Lake Formation, and manual permissions creating confusion

**Solution**:
- Unity Catalog as single governance layer
- Row/column level security
- Automated lineage and auditing
- Consistent access patterns

## Project Structure

```
databricks-lakehouse-platform/
├── architecture/
│   ├── diagrams/                  # Draw.io architecture diagrams
│   ├── decisions.md               # Architecture decision records
│   └── design-principles.md       # Core design philosophy
├── cloudformation/
│   ├── databricks-workspaces.yaml # VPC, subnets, IAM, workspace resources
│   ├── cross-account-iam.yaml     # Gov/Commercial cross-account IAM roles
│   ├── data-lake-buckets.yaml     # Bronze/Silver/Gold/Unstructured/Iceberg buckets
│   └── master-stack.yaml          # Nested stack orchestration
├── notebooks/
│   ├── 01_data_discovery.py
│   ├── 02_iceberg_to_delta.py
│   ├── 03_unstructured_metadata.py
│   └── 04_ml_feature_engineering.py
├── scripts/
│   ├── deploy-infrastructure.sh
│   ├── setup-unity-catalog.sh
│   ├── deploy-databricks-resources.sh
│   ├── setup-monitoring.sh
│   └── cleanup.sh
├── docs/
│   ├── SETUP_GUIDE.md
│   ├── UNITY_CATALOG_GUIDE.md
│   ├── PIPELINE_MIGRATION.md
│   ├── TROUBLESHOOTING.md
│   └── 30-60-90-DAY-PLAN.md
└── README.md
```

## Technology Stack

### Cloud & Infrastructure
- **AWS**: S3, Redshift, Glue, Athena, Lambda, CloudFormation, IAM
- **Databricks**: Workspace, Unity Catalog, Workflows, SQL Warehouses
- **Infrastructure as Code**: Terraform, CloudFormation

### Data & Storage
- **Formats**: Delta Lake, Apache Iceberg, Parquet
- **Storage**: S3 (Data Lake Gen2 pattern), Cross-account buckets
- **Catalogs**: Unity Catalog, AWS Glue, Lake Formation

### Compute & Processing
- **Processing**: Apache Spark, Databricks SQL, Python
- **Orchestration**: Databricks Workflows, scheduled jobs
- **Integration**: JDBC (Redshift), S3 APIs, Athena

### Governance & Security
- **Access Control**: Unity Catalog RBAC, IAM roles, bucket policies
- **Auditing**: Unity Catalog audit logs, CloudTrail
- **Secrets**: AWS Secrets Manager, Databricks Secrets

## Implementation Phases

### Phase 1: Foundation (Weeks 1-4)
- Unity Catalog setup with external locations
- 3-workspace strategy (Dev/Staging/Prod) via CloudFormation
- Cross-account IAM roles
- Iceberg table synchronization

**Deliverables**:
- Working Unity Catalog metastore
- Dev and Prod workspaces
- External S3 access validated
- CloudFormation templates

### Phase 2: Pipeline Modernization (Weeks 5-8)
- Redshift extractor migration to Databricks Workflows
- Unstructured data pipeline (Nessie processor)
- Medallion architecture (Bronze/Silver/Gold)
- S3 Metadata Service integration

**Deliverables**:
- Production pipelines migrated
- Delta Lake tables operational
- Monitoring dashboards
- Performance benchmarks

### Phase 3: Advanced Platform (Weeks 9-12)
- Feature Store for ML
- Lakehouse Monitoring for data quality
- Cost allocation and showback
- CI/CD pipeline (GitHub Actions)

**Deliverables**:
- AI/ML-ready platform
- Automated deployments
- Cost visibility dashboards
- Production-grade monitoring

## Success Metrics

| Metric | Before | After (3 months) |
|--------|--------|-----------------|
| Pipeline timeout failures | High (Lambda) | Near zero |
| Data onboarding time | Weeks | Days |
| Cross-account access | Manual/Complex | Self-service |
| Cost visibility | Low | Detailed showback |
| Data discovery time | Hours | Minutes |
| AI/ML readiness | None | Feature Store available |

## Getting Started

### Prerequisites
- AWS account with appropriate permissions
- Databricks workspace (trial or full)
- AWS CLI configured
- Databricks CLI
- jq
- Python 3.8+

### Quick Start

1. **Clone and configure**
```bash
git clone <repository-url>
cd databricks-lakehouse-platform
cp .env.example .env
# Edit .env with your AWS and Databricks credentials
```

2. **Deploy infrastructure**
```bash
./scripts/deploy-infrastructure.sh --environment dev --region us-east-1
```

3. **Configure Unity Catalog**
```bash
./scripts/setup-unity-catalog.sh
```

4. **Deploy Databricks resources**
```bash
./scripts/deploy-databricks-resources.sh
```

5. **Set up monitoring**
```bash
./scripts/setup-monitoring.sh
```

Detailed setup instructions in [docs/SETUP_GUIDE.md](docs/SETUP_GUIDE.md)

## Documentation

- [Setup Guide](docs/SETUP_GUIDE.md) - Complete installation and configuration
- [Unity Catalog Guide](docs/UNITY_CATALOG_GUIDE.md) - Governance setup and best practices
- [Pipeline Migration](docs/PIPELINE_MIGRATION.md) - Migrating from Lambda to Databricks
- [30-60-90 Day Plan](docs/30-60-90-DAY-PLAN.md) - Phased implementation roadmap
- [Troubleshooting](docs/TROUBLESHOOTING.md) - Common issues and solutions

## Key Architectural Decisions

### Why Unity Catalog?
- Single governance layer across all data sources
- Eliminates Glue/Lake Formation confusion
- Enables row/column level security
- Provides automated lineage

### Why Keep Iceberg?
- Already integrated with AWS services
- Avoid data rewrites
- Use as interchange format
- Delta for optimization layer

### Why Multi-Workspace?
- Clear dev/prod separation
- Safe experimentation
- Cost allocation
- Promotion workflow

### Why CloudFormation Over Terraform?
- Aligns with existing AWS practices
- Security scanning already in place
- Team familiarity
- Single IaC approach for AWS resources

## Real-World Impact

This architecture directly addresses production challenges:

1. **Eliminates Lambda timeout failures** in Redshift extraction (681 tables)
2. **Solves S3 Metadata Service limitations** with Athena snapshot pattern
3. **Unifies governance** across structured and unstructured data
4. **Enables AI/ML** without architectural rewrites
5. **Provides cost visibility** with proper tagging and monitoring

## Cost Optimization

- Cluster policies to prevent oversized instances
- Auto-scaling for variable workloads
- Spot instances for dev/test
- Automated shutdown schedules
- Usage monitoring and alerting
- Serverless SQL for BI workloads

Estimated monthly cost: $500-1000 for small-scale implementation

## Security & Compliance

- Cross-account IAM with least-privilege
- Unity Catalog RBAC
- Data masking and row-level security
- Audit logging (Unity Catalog + CloudTrail)
- Secrets management via AWS Secrets Manager
- VPC isolation
- Network security groups

## Contributing

This is a portfolio demonstration project. For production use:
1. Review and customize for your specific AWS account structure
2. Update IAM policies for your security requirements
3. Adjust cluster policies for your workload patterns
4. Implement backup and disaster recovery procedures

## License

MIT License - See LICENSE file for details

## Author

**Senior Platform Engineer** specializing in:
- Cloud data platforms (AWS, Azure, GCP)
- Databricks lakehouse architecture
- Data governance and security
- Platform engineering and DevOps
- AI/ML infrastructure

## Acknowledgments

Architecture patterns inspired by:
- Databricks Lakehouse Reference Architecture
- AWS Well-Architected Framework
- Real-world enterprise data platform implementations
- Platform engineering best practices

## Contact & Portfolio

- **Portfolio**: [leonix.online](https://leonix.online)
- **GitHub**: [github.com/leonix33](https://github.com/leonix33)
- **LinkedIn**: Connect for more projects and insights

---

**Note**: This is a comprehensive architecture demonstration project showcasing production-grade Databricks platform design for AWS environments. It solves real-world challenges including Lambda limitations, S3 Metadata Service restrictions, cross-account governance, and AI/ML readiness.
