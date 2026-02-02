# Pipeline Migration Guide

## Goal

Migrate Lambda-based Redshift extraction and unstructured pipelines to Databricks Workflows to eliminate timeout constraints and improve observability.

## Why Migrate

- Lambda 55-second timeout for 681 tables
- Limited retry/observability
- No built-in lineage

## Migration Steps

1. **Inventory existing Lambda jobs**
   - Source systems, tables, schedules
   - Current retry logic

2. **Create Databricks workflows**
   - Parallel JDBC extraction
   - Batch size tuned per source
   - Retries configured at task-level

3. **Implement staging (Bronze)**
   - Land raw data in Bronze
   - Use partitioned writes

4. **Validate and promote**
   - Validate row counts and schema drift
   - Promote to Silver and Gold

5. **Monitoring and alerts**
   - Set job failure alerts
   - Capture metrics in UC or Delta tables

## Reference Workflows

- **Redshift Extractor**: Parallel JDBC reads to Bronze
- **Iceberg → Delta**: Transform to Silver, optimize
- **Unstructured Pipeline**: Metadata + text extraction

## Operational Considerations

- Tune cluster size by source table size
- Use autoscaling for variable workload
- Keep job clusters ephemeral
- Emit lineage and metrics to monitoring tables
