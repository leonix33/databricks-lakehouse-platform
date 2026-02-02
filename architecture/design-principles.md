# Design Principles

1. **Governance First** — Unity Catalog is the single source of truth.
2. **No Data Movement** — Use external locations, keep S3 as system of record.
3. **Separation of Concerns** — Dev/Prod isolation and clear ownership boundaries.
4. **Interoperability** — Iceberg for interchange, Delta for optimization.
5. **Automation by Default** — CloudFormation and scripts for repeatability.
6. **Observability Built-In** — Metrics, logs, and alerts from day one.
7. **Security by Design** — Least privilege, auditability, and compliance.
