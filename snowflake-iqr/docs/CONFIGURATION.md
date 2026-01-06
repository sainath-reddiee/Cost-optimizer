# IQR Configuration Guide

## Overview

The Intelligent Query Router (IQR) is configured via the `config/iqr_config.yaml` file. This guide explains all configuration parameters and provides tuning recommendations.

## Configuration File Location

```
snowflake-iqr/config/iqr_config.yaml
```

## Configuration Sections

### 1. Routing Rules

Controls the 6 deterministic routing rules.

```yaml
routing:
  rules:
    dataset_size_mb: 500        # Max dataset size for DuckDB
    large_join_mb: 100          # Max join table size
    window_functions: "reject"  # Always route to Snowflake
    mutations: "reject"         # Always route to Snowflake
    complex_operations: "reject_with_confidence_95"
```

**Tuning Recommendations:**
- **dataset_size_mb**: Start with 500MB. Increase to 1000MB if DuckDB handles larger datasets well.
- **large_join_mb**: Start with 100MB. Monitor fallback rate; decrease if many OOM errors.

### 2. Metadata Collection

Controls metadata caching and collection behavior.

```yaml
routing:
  metadata:
    cache_ttl_hours: 1                    # Cache validity
    collection_timeout_seconds: 30        # Max collection time
    freshness_check_enabled: true
    use_storage_metrics_fallback: true
```

**Tuning Recommendations:**
- **cache_ttl_hours**: Increase to 4-6 hours for stable tables, decrease to 15 minutes for frequently updated tables.
- **collection_timeout_seconds**: Increase to 60s if metadata queries are slow.

### 3. DuckDB Execution

Controls DuckDB container behavior.

```yaml
duckdb:
  execution:
    timeout_seconds: 300        # 5 minutes
    memory_limit_mb: 2048       # 2 GB
    cpu_cores: 2
    max_concurrent_queries: 10
```

**Tuning Recommendations:**
- **timeout_seconds**: Increase to 600s (10 min) for complex analytical queries.
- **memory_limit_mb**: Increase to 4096MB if you have larger datasets (adjust dataset_size_mb accordingly).
- **cpu_cores**: Increase to 4 for better parallelism.

### 4. Logging

Controls execution log retention and detail level.

```yaml
logging:
  execution_log:
    retention_days: 30
    query_hash_algorithm: "SHA256"
    store_query_text: false       # NEVER set to true (PII risk)
    log_rule_evaluations: true
```

**Tuning Recommendations:**
- **retention_days**: Increase to 90 days for compliance requirements.
- **log_rule_evaluations**: Set to false to reduce log size (loses debugging info).

### 5. Monitoring & Alerts

Controls alerting thresholds.

```yaml
monitoring:
  alerts:
    fallback_rate_threshold: 5.0          # Alert if > 5%
    timeout_rate_threshold: 2.0           # Alert if > 2%
    metadata_cache_hit_threshold: 80.0    # Alert if < 80%
```

**Tuning Recommendations:**
- **fallback_rate_threshold**: Lower to 3% for stricter monitoring, raise to 10% during initial rollout.
- **timeout_rate_threshold**: Lower to 1% if timeouts indicate DuckDB underperformance.

### 6. Security

Controls RBAC and encryption.

```yaml
security:
  rbac:
    enforce_user_isolation: true
    allow_admin_override: true
  encryption:
    query_hash_enabled: true
    pii_masking_enabled: true
```

**Tuning Recommendations:**
- **Never disable** `enforce_user_isolation` or `query_hash_enabled` (security risk).

## Loading Configuration

Configuration is loaded into the `T_CONFIG` table during setup:

```sql
-- View current configuration
SELECT * FROM IQR_APP.APP.T_CONFIG;

-- Update a configuration value (admin only)
UPDATE IQR_APP.APP.T_CONFIG
SET config_value = TO_VARIANT(1000)
WHERE config_key = 'routing.rules.dataset_size_mb';
```

## Environment-Specific Configuration

For different environments (dev, staging, prod), maintain separate YAML files:

```
config/iqr_config.dev.yaml
config/iqr_config.staging.yaml
config/iqr_config.prod.yaml
```

Load the appropriate file during setup.

## Performance Tuning Checklist

1. **Monitor fallback rate** (target: < 5%)
   - If high: Increase `dataset_size_mb` or `memory_limit_mb`

2. **Monitor timeout rate** (target: < 2%)
   - If high: Increase `timeout_seconds` or route more queries to Snowflake

3. **Monitor cache hit rate** (target: > 80%)
   - If low: Increase `cache_ttl_hours`

4. **Monitor DuckDB memory usage**
   - If frequent OOM: Decrease `dataset_size_mb` or increase `memory_limit_mb`

5. **Monitor metadata collection time**
   - If slow: Increase `collection_timeout_seconds` or use `TABLE_STORAGE_METRICS` fallback

## Troubleshooting

See [TROUBLESHOOTING.md](TROUBLESHOOTING.md) for common configuration issues.
