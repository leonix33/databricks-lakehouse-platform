# Databricks notebook source
# MAGIC %md
# MAGIC # 04 - ML Feature Engineering
# MAGIC Build a simple feature set from Gold analytics tables.

# COMMAND ----------

dbutils.widgets.text("source_table", "commercial_gold.analytics.transactions")
dbutils.widgets.text("target_table", "commercial_gold.ml_features.transaction_features")

source_table = dbutils.widgets.get("source_table")
target_table = dbutils.widgets.get("target_table")

# COMMAND ----------

from pyspark.sql.functions import col, sum as _sum, avg, count

# Example feature engineering
source_df = spark.table(source_table)

features_df = (
    source_df
    .groupBy("customer_id")
    .agg(
        count("transaction_id").alias("txn_count"),
        _sum("amount").alias("total_amount"),
        avg("amount").alias("avg_amount")
    )
)

features_df.display()

# COMMAND ----------

# Save feature table
features_df.write.format("delta").mode("overwrite").saveAsTable(target_table)
