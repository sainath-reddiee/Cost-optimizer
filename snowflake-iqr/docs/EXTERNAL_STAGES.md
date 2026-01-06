# External Stage Configuration Guide

## Overview

The IQR (Intelligent Query Router) supports querying data from external cloud storage (AWS S3, Azure Blob Storage, Google Cloud Storage) via Snowflake external stages. This allows DuckDB to access data stored outside of Snowflake for cost-effective query execution.

## Why Use External Stages?

- **Cost Efficiency**: Query data directly from S3/Azure/GCS without loading it into Snowflake
- **DuckDB Integration**: DuckDB can read Parquet, CSV, and JSON files from external stages
- **Data Lake Support**: Query your data lake directly through IQR
- **Reduced Storage Costs**: No need to duplicate data in Snowflake

---

## AWS S3 Configuration

### Option 1: Using AWS Access Keys (Development/Testing)

**⚠️ Not recommended for production** - Use IAM roles instead.

```sql
CREATE STAGE IF NOT EXISTS IQR_EXTERNAL_STAGE_S3
  URL = 's3://your-bucket-name/path/to/data/'
  CREDENTIALS = (
    AWS_KEY_ID = 'AKIAIOSFODNN7EXAMPLE'
    AWS_SECRET_KEY = 'wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY'
  )
  FILE_FORMAT = (
    TYPE = 'PARQUET'
    COMPRESSION = 'AUTO'
  )
  COMMENT = 'External stage for S3 data access';

-- Grant access
GRANT USAGE ON STAGE IQR_EXTERNAL_STAGE_S3 TO ROLE IQR_USER_ROLE;
GRANT USAGE ON STAGE IQR_EXTERNAL_STAGE_S3 TO ROLE IQR_ADMIN_ROLE;
```

### Option 2: Using AWS IAM Role (Production - Recommended)

**Step 1: Create Storage Integration in Snowflake**

```sql
-- Run as ACCOUNTADMIN
USE ROLE ACCOUNTADMIN;

CREATE STORAGE INTEGRATION s3_iqr_integration
  TYPE = EXTERNAL_STAGE
  STORAGE_PROVIDER = 'S3'
  ENABLED = TRUE
  STORAGE_AWS_ROLE_ARN = 'arn:aws:iam::123456789012:role/snowflake-s3-role'
  STORAGE_ALLOWED_LOCATIONS = ('s3://your-bucket-name/path/to/data/');

-- Get the IAM user ARN and External ID for AWS trust policy
DESC STORAGE INTEGRATION s3_iqr_integration;
```

**Step 2: Configure AWS IAM Trust Policy**

In AWS IAM, create a role with this trust policy:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Principal": {
        "AWS": "arn:aws:iam::123456789012:user/snowflake-user"
      },
      "Action": "sts:AssumeRole",
      "Condition": {
        "StringEquals": {
          "sts:ExternalId": "SNOWFLAKE_EXTERNAL_ID_FROM_DESC"
        }
      }
    }
  ]
}
```

**Step 3: Add S3 Permissions Policy**

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": [
        "s3:GetObject",
        "s3:GetObjectVersion",
        "s3:ListBucket",
        "s3:GetBucketLocation"
      ],
      "Resource": [
        "arn:aws:s3:::your-bucket-name/path/to/data/*",
        "arn:aws:s3:::your-bucket-name"
      ]
    }
  ]
}
```

**Step 4: Create External Stage**

```sql
CREATE STAGE IF NOT EXISTS IQR_EXTERNAL_STAGE_S3
  URL = 's3://your-bucket-name/path/to/data/'
  STORAGE_INTEGRATION = s3_iqr_integration
  FILE_FORMAT = (
    TYPE = 'PARQUET'
    COMPRESSION = 'AUTO'
  )
  COMMENT = 'External stage for S3 data access via IAM role';

-- Grant access
GRANT USAGE ON INTEGRATION s3_iqr_integration TO ROLE IQR_ADMIN_ROLE;
GRANT USAGE ON STAGE IQR_EXTERNAL_STAGE_S3 TO ROLE IQR_USER_ROLE;
GRANT USAGE ON STAGE IQR_EXTERNAL_STAGE_S3 TO ROLE IQR_ADMIN_ROLE;
```

---

## Azure Blob Storage Configuration

### Using SAS Token

```sql
CREATE STAGE IF NOT EXISTS IQR_EXTERNAL_STAGE_AZURE
  URL = 'azure://myaccount.blob.core.windows.net/mycontainer/path/'
  CREDENTIALS = (
    AZURE_SAS_TOKEN = 'sv=2020-08-04&ss=bfqt&srt=sco&sp=rwdlacupitfx&se=...'
  )
  FILE_FORMAT = (
    TYPE = 'PARQUET'
    COMPRESSION = 'AUTO'
  )
  COMMENT = 'External stage for Azure Blob Storage';

GRANT USAGE ON STAGE IQR_EXTERNAL_STAGE_AZURE TO ROLE IQR_USER_ROLE;
```

### Using Storage Integration (Recommended)

```sql
-- Create storage integration
CREATE STORAGE INTEGRATION azure_iqr_integration
  TYPE = EXTERNAL_STAGE
  STORAGE_PROVIDER = 'AZURE'
  ENABLED = TRUE
  AZURE_TENANT_ID = 'your-tenant-id'
  STORAGE_ALLOWED_LOCATIONS = ('azure://myaccount.blob.core.windows.net/mycontainer/');

-- Create stage
CREATE STAGE IF NOT EXISTS IQR_EXTERNAL_STAGE_AZURE
  URL = 'azure://myaccount.blob.core.windows.net/mycontainer/path/'
  STORAGE_INTEGRATION = azure_iqr_integration
  FILE_FORMAT = (
    TYPE = 'PARQUET'
    COMPRESSION = 'AUTO'
  );
```

---

## Google Cloud Storage Configuration

```sql
-- Create storage integration
CREATE STORAGE INTEGRATION gcs_iqr_integration
  TYPE = EXTERNAL_STAGE
  STORAGE_PROVIDER = 'GCS'
  ENABLED = TRUE
  STORAGE_ALLOWED_LOCATIONS = ('gcs://your-bucket-name/path/');

-- Create stage
CREATE STAGE IF NOT EXISTS IQR_EXTERNAL_STAGE_GCS
  URL = 'gcs://your-bucket-name/path/to/data/'
  STORAGE_INTEGRATION = gcs_iqr_integration
  FILE_FORMAT = (
    TYPE = 'PARQUET'
    COMPRESSION = 'AUTO'
  )
  COMMENT = 'External stage for GCS data access';

GRANT USAGE ON STAGE IQR_EXTERNAL_STAGE_GCS TO ROLE IQR_USER_ROLE;
```

---

## Supported File Formats

### Parquet (Recommended)
```sql
FILE_FORMAT = (
  TYPE = 'PARQUET'
  COMPRESSION = 'AUTO'
)
```

### CSV
```sql
FILE_FORMAT = (
  TYPE = 'CSV'
  FIELD_DELIMITER = ','
  SKIP_HEADER = 1
  COMPRESSION = 'GZIP'
)
```

### JSON
```sql
FILE_FORMAT = (
  TYPE = 'JSON'
  COMPRESSION = 'AUTO'
)
```

---

## Testing Your External Stage

### List Files
```sql
LIST @IQR_EXTERNAL_STAGE_S3;
```

### Query Data
```sql
SELECT $1, $2, $3
FROM @IQR_EXTERNAL_STAGE_S3/sample.parquet
LIMIT 10;
```

### Use with IQR
```sql
-- Query will be routed through IQR to DuckDB if it meets routing criteria
CALL SP_ROUTE_QUERY(
  'SELECT * FROM @IQR_EXTERNAL_STAGE_S3/sales_data.parquet WHERE date >= ''2024-01-01''',
  CURRENT_ROLE()
);
```

---

## Security Best Practices

1. **Use IAM Roles/Storage Integrations** instead of access keys
2. **Limit permissions** to read-only (GetObject, ListBucket)
3. **Restrict paths** using `STORAGE_ALLOWED_LOCATIONS`
4. **Rotate credentials** regularly if using access keys
5. **Enable encryption** on your S3/Azure/GCS buckets
6. **Use VPC endpoints** for private connectivity (AWS)
7. **Monitor access** via CloudTrail/Azure Monitor/GCS logs

---

## Troubleshooting

### Error: "Access Denied"
- Check IAM role trust policy and permissions
- Verify External ID matches Snowflake's requirement
- Ensure bucket policy allows Snowflake access

### Error: "Stage does not exist"
- Verify stage name: `SHOW STAGES;`
- Check role has USAGE permission on stage

### Error: "File not found"
- List files: `LIST @stage_name;`
- Check path and file name (case-sensitive)

### Performance Issues
- Use Parquet for best performance with DuckDB
- Partition data by date/region for faster queries
- Use columnar formats (Parquet, ORC)

---

## Next Steps

1. Choose your cloud provider (AWS/Azure/GCS)
2. Create storage integration (production) or use credentials (dev)
3. Create external stage
4. Grant permissions to IQR roles
5. Test with sample queries
6. Monitor query performance via `V_ROUTING_METRICS`

For more information, see:
- [Snowflake External Stages Documentation](https://docs.snowflake.com/en/user-guide/data-load-s3)
- [DuckDB S3 Support](https://duckdb.org/docs/extensions/httpfs.html)
