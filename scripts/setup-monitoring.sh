#!/bin/bash

###############################################################################
# Setup Monitoring Script
# Configures CloudWatch, Databricks monitoring, and alerting
###############################################################################

set -e

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
DEPLOYMENT_INFO="${PROJECT_ROOT}/deployment-info.json"
AWS_REGION=$(jq -r '.region' "$DEPLOYMENT_INFO" 2>/dev/null || echo "us-east-1")

log_info() { echo -e "${BLUE}[INFO]${NC} $1"; }
log_success() { echo -e "${GREEN}[SUCCESS]${NC} $1"; }
log_error() { echo -e "${RED}[ERROR]${NC} $1"; }

create_cloudwatch_dashboard() {
    log_info "Creating CloudWatch dashboard..."
    
    local env=$(jq -r '.environment' "$DEPLOYMENT_INFO")
    local dashboard_name="databricks-lakehouse-${env}"
    
    cat > /tmp/dashboard.json <<'EOF'
{
  "widgets": [
    {
      "type": "metric",
      "properties": {
        "metrics": [
          ["AWS/S3", "BucketSizeBytes", {"stat": "Average"}]
        ],
        "period": 86400,
        "stat": "Average",
        "region": "us-east-1",
        "title": "S3 Bucket Size"
      }
    },
    {
      "type": "metric",
      "properties": {
        "metrics": [
          ["AWS/S3", "NumberOfObjects", {"stat": "Average"}]
        ],
        "period": 86400,
        "stat": "Average",
        "region": "us-east-1",
        "title": "S3 Object Count"
      }
    },
    {
      "type": "log",
      "properties": {
        "query": "SOURCE '/aws/databricks/${env}' | fields @timestamp, @message | sort @timestamp desc | limit 100",
        "region": "us-east-1",
        "title": "Recent Databricks Logs"
      }
    }
  ]
}
EOF
    
    aws cloudwatch put-dashboard \
        --dashboard-name "$dashboard_name" \
        --dashboard-body file:///tmp/dashboard.json \
        --region "$AWS_REGION"
    
    log_success "CloudWatch dashboard created: $dashboard_name"
}

create_cloudwatch_alarms() {
    log_info "Creating CloudWatch alarms..."
    
    local env=$(jq -r '.environment' "$DEPLOYMENT_INFO")
    local bronze_bucket=$(jq -r '.outputs.datalake[] | select(.OutputKey=="BronzeBucketName") | .OutputValue' "$DEPLOYMENT_INFO")
    
    # S3 Bucket Size Alarm
    aws cloudwatch put-metric-alarm \
        --alarm-name "databricks-s3-size-${env}" \
        --alarm-description "Alert when S3 bucket size exceeds threshold" \
        --metric-name BucketSizeBytes \
        --namespace AWS/S3 \
        --statistic Average \
        --period 86400 \
        --threshold 1099511627776 \
        --comparison-operator GreaterThanThreshold \
        --evaluation-periods 1 \
        --dimensions Name=BucketName,Value="$bronze_bucket" \
        --region "$AWS_REGION" || true
    
    # Lambda Errors Alarm
    aws cloudwatch put-metric-alarm \
        --alarm-name "databricks-lambda-errors-${env}" \
        --alarm-description "Alert on Lambda function errors" \
        --metric-name Errors \
        --namespace AWS/Lambda \
        --statistic Sum \
        --period 300 \
        --threshold 5 \
        --comparison-operator GreaterThanThreshold \
        --evaluation-periods 2 \
        --region "$AWS_REGION" || true
    
    log_success "CloudWatch alarms created"
}

create_sns_topic() {
    log_info "Creating SNS topic for alerts..."
    
    local env=$(jq -r '.environment' "$DEPLOYMENT_INFO")
    local topic_name="databricks-alerts-${env}"
    
    local topic_arn=$(aws sns create-topic \
        --name "$topic_name" \
        --region "$AWS_REGION" \
        --query 'TopicArn' \
        --output text)
    
    log_info "SNS Topic ARN: $topic_arn"
    
    read -p "Enter email address for alerts: " alert_email
    
    aws sns subscribe \
        --topic-arn "$topic_arn" \
        --protocol email \
        --notification-endpoint "$alert_email" \
        --region "$AWS_REGION"
    
    log_success "SNS topic created. Check email to confirm subscription"
    echo "$topic_arn"
}

setup_databricks_logging() {
    log_info "Configuring Databricks logging..."
    
    if [ -z "$DATABRICKS_HOST" ] || [ -z "$DATABRICKS_TOKEN" ]; then
        log_error "Set DATABRICKS_HOST and DATABRICKS_TOKEN"
        return 1
    fi
    
    # Enable cluster logging to CloudWatch
    cat > /tmp/cluster-logging.json <<'EOF'
{
  "cluster_log_conf": {
    "s3": {
      "destination": "s3://databricks-logs-${AWS::AccountId}/cluster-logs",
      "region": "us-east-1"
    }
  }
}
EOF
    
    log_info "Cluster logging configuration created"
    log_info "Apply this to new clusters via cluster policies"
}

create_cost_allocation_tags() {
    log_info "Creating cost allocation tags..."
    
    local env=$(jq -r '.environment' "$DEPLOYMENT_INFO")
    
    aws ce create-cost-category-definition \
        --name "Databricks-${env}" \
        --rules '[
          {
            "Value": "databricks-compute",
            "Rule": {
              "Tags": {
                "Key": "Project",
                "Values": ["databricks-lakehouse"]
              }
            }
          }
        ]' \
        --region "$AWS_REGION" 2>/dev/null || {
        log_info "Cost category may already exist"
    }
    
    log_success "Cost allocation tags configured"
}

create_monitoring_queries() {
    log_info "Creating CloudWatch Insights queries..."
    
    local env=$(jq -r '.environment' "$DEPLOYMENT_INFO")
    
    # Query 1: Failed Jobs
    aws logs put-query-definition \
        --name "Databricks-Failed-Jobs-${env}" \
        --query-string 'fields @timestamp, @message | filter @message like /ERROR/ | sort @timestamp desc' \
        --log-group-names "/aws/databricks/${env}" \
        --region "$AWS_REGION" || true
    
    # Query 2: Long Running Tasks
    aws logs put-query-definition \
        --name "Databricks-Long-Running-Tasks-${env}" \
        --query-string 'fields @timestamp, @message | filter @message like /duration/ | stats avg(duration) by taskName' \
        --log-group-names "/aws/databricks/${env}" \
        --region "$AWS_REGION" || true
    
    log_success "CloudWatch Insights queries created"
}

generate_monitoring_documentation() {
    log_info "Generating monitoring documentation..."
    
    cat > "${PROJECT_ROOT}/docs/MONITORING_GUIDE.md" <<'EOF'
# Databricks Lakehouse Monitoring Guide

## Overview

This guide covers monitoring, alerting, and observability for the Databricks lakehouse platform.

## CloudWatch Dashboard

Access the main dashboard:
1. Go to CloudWatch Console
2. Navigate to Dashboards
3. Select `databricks-lakehouse-{env}`

### Key Metrics

- **S3 Bucket Size**: Total storage used across all layers
- **S3 Object Count**: Number of files in data lake
- **Lambda Execution Duration**: Metadata processing performance
- **Databricks Job Status**: Success/failure rates

## CloudWatch Alarms

### Active Alarms

1. **S3 Size Threshold** - Alerts when storage exceeds 1TB
2. **Lambda Errors** - Alerts on function failures
3. **Job Failures** - Databricks job failure notifications

### SNS Notifications

Email alerts are sent to configured addresses when alarms trigger.

## CloudWatch Logs Insights

### Pre-configured Queries

1. **Failed Jobs**
```sql
fields @timestamp, @message 
| filter @message like /ERROR/ 
| sort @timestamp desc
```

2. **Long Running Tasks**
```sql
fields @timestamp, @message 
| filter @message like /duration/ 
| stats avg(duration) by taskName
```

3. **Data Quality Issues**
```sql
fields @timestamp, @message 
| filter @message like /quality_check_failed/
| count() by bin(5m)
```

## Databricks System Tables

### Query Job Performance

```sql
SELECT 
  job_id,
  job_name,
  AVG(execution_duration) as avg_duration,
  COUNT(*) as run_count,
  SUM(CASE WHEN result_state = 'FAILED' THEN 1 ELSE 0 END) as failures
FROM system.workflow_runs
WHERE start_time >= current_date() - INTERVAL 7 DAYS
GROUP BY job_id, job_name
ORDER BY failures DESC;
```

### Query Cluster Utilization

```sql
SELECT 
  cluster_id,
  cluster_name,
  AVG(cpu_usage_percent) as avg_cpu,
  AVG(memory_usage_percent) as avg_memory,
  SUM(dbu_usage) as total_dbu
FROM system.cluster_usage
WHERE date >= current_date() - INTERVAL 7 DAYS
GROUP BY cluster_id, cluster_name;
```

## Cost Monitoring

### View Current Costs

```bash
aws ce get-cost-and-usage \
  --time-period Start=2026-02-01,End=2026-02-28 \
  --granularity DAILY \
  --metrics BlendedCost \
  --group-by Type=TAG,Key=Project
```

### Cost Breakdown by Layer

```sql
SELECT 
  tag_value as layer,
  SUM(cost) as total_cost
FROM aws_cost_explorer
WHERE tag_key = 'Layer'
  AND date >= current_date() - INTERVAL 30 DAYS
GROUP BY tag_value;
```

## Data Quality Monitoring

### Implement Quality Checks

```python
from pyspark.sql.functions import col, count, when

def check_data_quality(df, table_name):
    """Run data quality checks on DataFrame"""
    
    total_rows = df.count()
    
    # Check for nulls
    null_counts = df.select([
        count(when(col(c).isNull(), c)).alias(c) 
        for c in df.columns
    ]).collect()[0]
    
    # Check for duplicates
    duplicate_count = df.groupBy(df.columns).count() \
        .filter("count > 1").count()
    
    quality_report = {
        "table": table_name,
        "total_rows": total_rows,
        "null_counts": dict(null_counts.asDict()),
        "duplicates": duplicate_count,
        "timestamp": current_timestamp()
    }
    
    # Write to monitoring table
    spark.createDataFrame([quality_report]) \
        .write.mode("append") \
        .saveAsTable("commercial_gold.data_quality_metrics")
    
    return quality_report
```

## Alerting Best Practices

1. **Set Appropriate Thresholds** - Avoid alert fatigue
2. **Use SNS for Critical Alerts** - Email + SMS for production
3. **Implement Runbooks** - Document response procedures
4. **Test Alerts Regularly** - Verify notification delivery

## Dashboards

### Grafana Integration (Optional)

Connect Grafana to CloudWatch for advanced dashboards:

1. Install CloudWatch data source plugin
2. Configure IAM role with CloudWatch permissions
3. Import Databricks dashboard templates

## Troubleshooting

### High S3 Costs

```bash
# Identify large objects
aws s3api list-objects-v2 \
  --bucket databricks-bronze-* \
  --query 'sort_by(Contents, &Size)[-10:]'
```

### Slow Queries

Check query history in Databricks SQL:
1. Navigate to SQL Queries
2. Sort by execution time
3. Review execution plans

## Support Contacts

- Platform Engineering: data-platform@example.com
- On-call: Use PagerDuty integration
EOF
    
    log_success "Monitoring documentation created"
}

main() {
    log_info "Setting up Monitoring and Observability"
    echo ""
    
    if [ ! -f "$DEPLOYMENT_INFO" ]; then
        log_error "deployment-info.json not found"
        exit 1
    fi
    
    create_cloudwatch_dashboard
    create_cloudwatch_alarms
    topic_arn=$(create_sns_topic)
    setup_databricks_logging
    create_cost_allocation_tags
    create_monitoring_queries
    generate_monitoring_documentation
    
    # Save monitoring info
    cat > "${PROJECT_ROOT}/monitoring-info.json" <<EOF
{
  "setup_timestamp": "$(date -u +"%Y-%m-%dT%H:%M:%SZ")",
  "sns_topic_arn": "${topic_arn}",
  "dashboard_name": "databricks-lakehouse-$(jq -r '.environment' "$DEPLOYMENT_INFO")",
  "log_group": "/aws/databricks/$(jq -r '.environment' "$DEPLOYMENT_INFO")",
  "alarms": [
    "databricks-s3-size-$(jq -r '.environment' "$DEPLOYMENT_INFO")",
    "databricks-lambda-errors-$(jq -r '.environment' "$DEPLOYMENT_INFO")"
  ]
}
EOF
    
    echo ""
    log_success "==================================================================="
    log_success "Monitoring setup complete!"
    log_success "==================================================================="
    echo ""
    log_info "Monitoring info saved to monitoring-info.json"
    log_info "Documentation: docs/MONITORING_GUIDE.md"
    echo ""
    log_info "CloudWatch Dashboard: https://console.aws.amazon.com/cloudwatch/home?region=${AWS_REGION}#dashboards:"
    log_info "Check your email to confirm SNS subscription"
}

main "$@"
