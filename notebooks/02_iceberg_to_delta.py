# Databricks notebook source
# MAGIC %md
# MAGIC # 02 - Iceberg to Delta Conversion
# MAGIC Convert Iceberg tables to Delta for optimized analytics.

# COMMAND ----------

dbutils.widgets.text("source_catalog", "commercial_raw")
dbutils.widgets.text("source_schema", "iceberg")
dbutils.widgets.text("target_catalog", "commercial_silver")
dbutils.widgets.text("target_schema", "validated")

source_catalog = dbutils.widgets.get("source_catalog")
source_schema = dbutils.widgets.get("source_schema")
target_catalog = dbutils.widgets.get("target_catalog")
target_schema = dbutils.widgets.get("target_schema")

# COMMAND ----------

# Get all tables in source schema
source_tables = [row.tableName for row in spark.sql(
    f"SHOW TABLES IN {source_catalog}.{source_schema}").collect()]

# COMMAND ----------

for table in source_tables:
    source_table = f"{source_catalog}.{source_schema}.{table}"
    target_table = f"{target_catalog}.{target_schema}.{table}"
    
    df = spark.table(source_table)
    df.write.format("delta").mode("overwrite").saveAsTable(target_table)
    
    print(f"Converted {source_table} -> {target_table}")

# COMMAND ----------

# Optimize Delta tables
for table in source_tables:
    target_table = f"{target_catalog}.{target_schema}.{table}"
    spark.sql(f"OPTIMIZE {target_table}")
