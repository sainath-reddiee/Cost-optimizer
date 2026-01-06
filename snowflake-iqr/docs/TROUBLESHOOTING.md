# IQR Troubleshooting Guide

## Common Issues and Solutions

### Issue 1: Query Routes to Snowflake Instead of DuckDB

**Symptoms**: All queries route to Snowflake, none to DuckDB

**Possible Causes**:
1. Dataset size exceeds 500 MB threshold
2. Query contains window functions
3. Metadata collection failed

**Solutions**:
```sql
-- Check routing reason
SELECT execution_id, routing_reason, routing_confidence
FROM V_EXECUTION_LOG
ORDER BY created_at DESC
LIMIT 10;

-- Check rule evaluations
SELECT 
  execution_id,
  rule_1_dataset_size_passed,
  rule_2_no_window_passed,
  rule_3_no_large_join_passed,
  dataset_size_mb
FROM V_DEBUG_ROUTING  -- Admin only
ORDER BY created_at DESC
LIMIT 10;

-- Adjust thresholds if needed
UPDATE T_CONFIG
SET config_value = TO_VARIANT(1000)
WHERE config_key = 'routing.rules.dataset_size_mb';
```

---

### Issue 2: High Fallback Rate (> 5%)

**Symptoms**: Many queries routed to DuckDB but fallback to Snowflake

**Possible Causes**:
1. DuckDB running out of memory
2. Queries timing out
3. Data loading failures

**Solutions**:
```sql
-- Check fallback reasons
SELECT 
  fallback_reason,
  COUNT(*) as count
FROM V_EXECUTION_LOG
WHERE status = 'FALLBACK'
  AND created_at > CURRENT_DATE() - 7
GROUP BY fallback_reason
ORDER BY count DESC;

-- If OOM errors:
UPDATE T_CONFIG
SET config_value = TO_VARIANT(4096)
WHERE config_key = 'duckdb.execution.memory_limit_mb';

-- If timeouts:
UPDATE T_CONFIG
SET config_value = TO_VARIANT(600)
WHERE config_key = 'duckdb.execution.timeout_seconds';
```

---

### Issue 3: Metadata Cache Hit Rate Low (< 80%)

**Symptoms**: Slow routing decisions, high INFORMATION_SCHEMA load

**Possible Causes**:
1. Cache TTL too short
2. Tables frequently modified
3. Cache not being populated

**Solutions**:
```sql
-- Check cache hit rate
SELECT 
  DATE(created_at) as date,
  AVG(CASE WHEN metadata_cache_hit THEN 100.0 ELSE 0.0 END) as cache_hit_rate
FROM V_EXECUTION_LOG
WHERE created_at > CURRENT_DATE() - 7
GROUP BY DATE(created_at)
ORDER BY date DESC;

-- Increase cache TTL
UPDATE T_CONFIG
SET config_value = TO_VARIANT(4)
WHERE config_key = 'routing.metadata.cache_ttl_hours';

-- Manually refresh cache
CALL SP_REFRESH_METADATA_CACHE();
```

---

### Issue 4: Permission Denied Errors

**Symptoms**: Users cannot execute queries through IQR

**Possible Causes**:
1. Role not granted
2. Missing warehouse access
3. Missing INFORMATION_SCHEMA access

**Solutions**:
```sql
-- Grant IQR_USER_ROLE to user
GRANT ROLE IQR_USER_ROLE TO USER <username>;

-- Grant warehouse access
GRANT USAGE ON WAREHOUSE IQR_WH TO ROLE IQR_USER_ROLE;

-- Verify grants
SHOW GRANTS TO ROLE IQR_USER_ROLE;
```

---

### Issue 5: Views Return No Data

**Symptoms**: V_EXECUTION_LOG is empty for users

**Possible Causes**:
1. Row-level security filtering
2. No queries executed yet
3. Role mismatch

**Solutions**:
```sql
-- Check current role
SELECT CURRENT_ROLE();

-- Check if any data exists (admin only)
SELECT COUNT(*) FROM T_EXECUTION_LOG;

-- Verify RLS is working
SELECT * FROM V_EXECUTION_LOG;  -- Should only show current user's queries
```

---

### Issue 6: DuckDB Container Fails to Start

**Symptoms**: All DuckDB queries fail immediately

**Possible Causes**:
1. Container image not deployed
2. Snowpark Container Services not enabled
3. Container registry access denied

**Solutions**:
```
1. Verify Snowpark Container Services is enabled in your account
2. Build and push container image:
   docker build -t iqr-duckdb:latest container/
   docker push <registry>/iqr-duckdb:latest
3. Update manifest.yml with correct registry URL
```

---

### Issue 7: Slow Metadata Collection

**Symptoms**: Routing decisions take > 30 seconds

**Possible Causes**:
1. INFORMATION_SCHEMA queries slow
2. Many tables in query
3. No cache hits

**Solutions**:
```sql
-- Check metadata collection time
SELECT 
  AVG(metadata_collection_time_ms) as avg_ms,
  MAX(metadata_collection_time_ms) as max_ms
FROM V_EXECUTION_LOG
WHERE created_at > CURRENT_DATE() - 1;

-- Increase timeout
UPDATE T_CONFIG
SET config_value = TO_VARIANT(60)
WHERE config_key = 'routing.metadata.collection_timeout_seconds';

-- Enable TABLE_STORAGE_METRICS fallback
UPDATE T_CONFIG
SET config_value = TO_VARIANT(TRUE)
WHERE config_key = 'routing.metadata.use_storage_metrics_fallback';
```

---

### Issue 8: Credit Savings Estimates Inaccurate

**Symptoms**: Estimated credits don't match actual savings

**Possible Causes**:
1. Simplified estimation model
2. Warehouse size mismatch
3. Query complexity not accounted for

**Solutions**:
```sql
-- Compare estimated vs actual (if tracking actual)
SELECT 
  DATE(created_at) as date,
  SUM(estimated_credit_saved) as estimated,
  SUM(actual_credit_used) as actual,
  SUM(estimated_credit_saved) - SUM(actual_credit_used) as difference
FROM V_EXECUTION_LOG
WHERE created_at > CURRENT_DATE() - 30
GROUP BY DATE(created_at);

-- Note: Credit estimation is simplified in v1
-- Will be refined based on actual usage patterns
```

---

## Diagnostic Queries

### Check System Health
```sql
SELECT 
  'Execution Log' as component,
  COUNT(*) as record_count,
  MIN(created_at) as oldest_record,
  MAX(created_at) as newest_record
FROM T_EXECUTION_LOG
UNION ALL
SELECT 
  'Metadata Cache',
  COUNT(*),
  MIN(cached_at),
  MAX(cached_at)
FROM T_METADATA_CACHE
UNION ALL
SELECT 
  'Metrics',
  COUNT(*),
  MIN(created_at),
  MAX(created_at)
FROM T_METRICS;
```

### Check Task Status
```sql
SHOW TASKS IN SCHEMA IQR_APP.APP;

-- Check task history
SELECT *
FROM TABLE(INFORMATION_SCHEMA.TASK_HISTORY())
WHERE name IN ('TASK_AGGREGATE_METRICS', 'TASK_CLEANUP_LOGS')
ORDER BY scheduled_time DESC
LIMIT 10;
```

### Check Configuration
```sql
SELECT 
  config_key,
  config_value,
  value_type,
  description
FROM T_CONFIG
ORDER BY config_key;
```

---

## Getting Help

1. **Check Logs**: Always start with V_EXECUTION_LOG and V_DEBUG_ROUTING
2. **Check Configuration**: Verify T_CONFIG has correct values
3. **Check Permissions**: Verify role grants with SHOW GRANTS
4. **Check Tasks**: Verify scheduled tasks are running
5. **Contact Support**: Provide execution_id for specific query issues

---

## Performance Optimization

### Reduce Fallback Rate
1. Increase DuckDB memory limit
2. Decrease dataset size threshold
3. Monitor and tune based on actual usage

### Improve Routing Speed
1. Increase metadata cache TTL
2. Pre-populate cache for frequently queried tables
3. Use TABLE_STORAGE_METRICS fallback

### Reduce Log Storage
1. Decrease retention period
2. Disable detailed rule logging
3. Archive old logs to external storage
