# Databricks notebook source
# MAGIC %md
# MAGIC # 03 - Unstructured Metadata Processing
# MAGIC Extract basic metadata from unstructured S3 files.

# COMMAND ----------

dbutils.widgets.text("unstructured_bucket", "s3://your-unstructured-bucket")
dbutils.widgets.text("target_catalog", "commercial_silver")
dbutils.widgets.text("target_schema", "unstructured_metadata")

data_path = dbutils.widgets.get("unstructured_bucket")
target_catalog = dbutils.widgets.get("target_catalog")
target_schema = dbutils.widgets.get("target_schema")

# COMMAND ----------

# List files (top-level)
files = dbutils.fs.ls(data_path)

# Build metadata records
records = [
    {
        "path": f.path,
        "name": f.name,
        "size": f.size
    }
    for f in files
]

metadata_df = spark.createDataFrame(records)
metadata_df.display()

# COMMAND ----------

# Persist metadata to Delta
spark.sql(f"CREATE SCHEMA IF NOT EXISTS {target_catalog}.{target_schema}")
metadata_df.write.format("delta").mode("append").saveAsTable(
    f"{target_catalog}.{target_schema}.file_metadata"
)
