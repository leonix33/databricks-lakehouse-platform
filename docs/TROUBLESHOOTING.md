# Troubleshooting

## Deployment Issues

### CloudFormation stack fails
- Review stack events in AWS Console
- Validate required parameters
- Ensure IAM permissions for stack creation

### S3 Access Denied
- Verify external location IAM role
- Confirm bucket policy allows the role
- Check KMS key permissions if enabled

### Unity Catalog errors
- Ensure metastore created and assigned
- Confirm storage credentials are valid
- Check workspace is UC-enabled

## Databricks Issues

### Jobs fail with permissions errors
- Verify UC grants for catalogs/schemas
- Ensure cluster policy allows required configs

### SQL Warehouse not starting
- Check workspace region capacity
- Validate serverless availability

### Notebook errors (missing libraries)
- Add required libraries via cluster config
- Ensure PyPI dependencies are available

## Monitoring Issues

### No alerts received
- Confirm SNS subscription email verified
- Check alarm state and evaluation periods

### Logs missing
- Verify CloudWatch log group exists
- Ensure cluster logging is enabled
