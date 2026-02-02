# Databricks notebook source
# MAGIC %md
# MAGIC # 01 - Data Discovery
# MAGIC Explore catalogs, schemas, and tables.

# COMMAND ----------

dbutils.widgets.text("catalog", "commercial_raw")
dbutils.widgets.text("schema", "iceberg")

catalog = dbutils.widgets.get("catalog")
schema = dbutils.widgets.get("schema")

# COMMAND ----------

# List catalogs
spark.sql("SHOW CATALOGS").show(truncate=False)

# COMMAND ----------

# List schemas in selected catalog
spark.sql(f"SHOW SCHEMAS IN {catalog}").show(truncate=False)

# COMMAND ----------

# List tables in selected schema
spark.sql(f"SHOW TABLES IN {catalog}.{schema}").show(truncate=False)

# COMMAND ----------

# Sample query (update table name)
# spark.sql(f"SELECT * FROM {catalog}.{schema}.your_table LIMIT 10").show()
