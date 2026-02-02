# Unity Catalog Guide

## Purpose

Unity Catalog provides centralized governance, access control, lineage, and auditing across all data sources.

## Key Components

- **Metastore**: Global metadata container
- **Storage Credentials**: IAM roles used by Unity Catalog
- **External Locations**: S3 paths governed by UC
- **Catalogs/Schemas**: Logical organization

## Recommended Structure

Catalogs:
- `gov_raw` — Gov account read-only data
- `commercial_raw` — Raw Iceberg sources
- `commercial_silver` — Cleaned/validated data
- `commercial_gold` — Curated/analytics-ready data

Schemas:
- `gov_raw.redshift`
- `commercial_raw.iceberg`
- `commercial_silver.validated`
- `commercial_gold.analytics`
- `commercial_gold.ml_features`

## Storage Credentials

Two credentials are created:
- `gov_s3_credential` (read-only)
- `commercial_s3_credential` (read/write)

These map to IAM roles created by CloudFormation.

## External Locations

External locations map the data lake buckets:
- `bronze_layer` → Bronze bucket
- `silver_layer` → Silver bucket
- `gold_layer` → Gold bucket
- `loch_ness_unstructured` → Unstructured bucket

## Permission Model

Suggested grants:
- **Metastore admins**: Full control
- **Data engineers**: Create/modify Silver and Gold
- **Data analysts**: Read Gold analytics
- **Data scientists**: Read/write ML features

## Best Practices

- Use schemas for team/domain boundaries
- Enforce least privilege by default
- Enable audit logs for UC events
- Avoid unmanaged tables for governed data

## Validation Queries

Run in a SQL notebook:

```sql
SHOW CATALOGS;
SHOW SCHEMAS IN commercial_gold;
SHOW TABLES IN commercial_gold.analytics;
```

## Troubleshooting

If external locations fail:
- Verify IAM role trust policy
- Ensure bucket policies allow the role
- Confirm S3 path exists
