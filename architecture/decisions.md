# Architecture Decisions

## ADR-001: Use Unity Catalog as Governance Layer
- **Decision**: Adopt Unity Catalog for centralized governance.
- **Rationale**: Unifies permissions, lineage, and auditing across all data.

## ADR-002: Keep S3 as System of Record
- **Decision**: Do not copy data into DBFS.
- **Rationale**: Maintain compliance and reduce storage duplication.

## ADR-003: Hybrid Format Strategy
- **Decision**: Use Iceberg for interchange, Delta for optimization.
- **Rationale**: Preserve compatibility with AWS services while optimizing analytics.

## ADR-004: CloudFormation for AWS IaC
- **Decision**: Use CloudFormation for all AWS resources.
- **Rationale**: Aligns with existing enterprise controls and scanning.
