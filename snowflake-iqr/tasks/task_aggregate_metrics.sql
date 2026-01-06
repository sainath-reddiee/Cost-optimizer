-- ============================================================================
-- Snowflake Native App: Intelligent Query Router (IQR)
-- Scheduled Task: Aggregate Metrics
-- ============================================================================
-- Runs hourly to aggregate T_EXECUTION_LOG into T_METRICS
-- Improves dashboard query performance
-- ============================================================================

USE SCHEMA IQR_APP.APP;

CREATE OR REPLACE TASK TASK_AGGREGATE_METRICS
  WAREHOUSE = IQR_WH
  SCHEDULE = '60 MINUTE'  -- Run every hour
  COMMENT = 'Aggregates execution logs into hourly metrics for dashboards'
AS
BEGIN
  -- Aggregate last hour's data
  INSERT INTO T_METRICS (
    metric_id,
    metric_hour,
    engine_used,
    status,
    execution_count,
    success_count,
    fallback_count,
    timeout_count,
    error_count,
    avg_runtime_seconds,
    min_runtime_seconds,
    max_runtime_seconds,
    p50_runtime_seconds,
    p95_runtime_seconds,
    p99_runtime_seconds,
    total_credits_saved,
    avg_credit_saved_per_query,
    avg_confidence,
    avg_dataset_size_mb,
    metadata_cache_hit_rate,
    created_at
  )
  SELECT
    UUID_STRING() as metric_id,
    DATE_TRUNC('HOUR', created_at) as metric_hour,
    target_engine as engine_used,
    status,
    COUNT(*) as execution_count,
    SUM(CASE WHEN status = 'SUCCESS' THEN 1 ELSE 0 END) as success_count,
    SUM(CASE WHEN status = 'FALLBACK' THEN 1 ELSE 0 END) as fallback_count,
    SUM(CASE WHEN status = 'TIMEOUT' THEN 1 ELSE 0 END) as timeout_count,
    SUM(CASE WHEN status = 'ERROR' THEN 1 ELSE 0 END) as error_count,
    AVG(runtime_seconds) as avg_runtime_seconds,
    MIN(runtime_seconds) as min_runtime_seconds,
    MAX(runtime_seconds) as max_runtime_seconds,
    PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY runtime_seconds) as p50_runtime_seconds,
    PERCENTILE_CONT(0.95) WITHIN GROUP (ORDER BY runtime_seconds) as p95_runtime_seconds,
    PERCENTILE_CONT(0.99) WITHIN GROUP (ORDER BY runtime_seconds) as p99_runtime_seconds,
    SUM(estimated_credit_saved) as total_credits_saved,
    AVG(estimated_credit_saved) as avg_credit_saved_per_query,
    AVG(routing_confidence) as avg_confidence,
    AVG(dataset_size_mb) as avg_dataset_size_mb,
    AVG(CASE WHEN metadata_cache_hit THEN 100.0 ELSE 0.0 END) as metadata_cache_hit_rate,
    CURRENT_TIMESTAMP() as created_at
  FROM T_EXECUTION_LOG
  WHERE created_at >= DATEADD('HOUR', -1, CURRENT_TIMESTAMP())
    AND created_at < DATE_TRUNC('HOUR', CURRENT_TIMESTAMP())
    -- Only aggregate data that hasn't been aggregated yet
    AND NOT EXISTS (
      SELECT 1 FROM T_METRICS m
      WHERE m.metric_hour = DATE_TRUNC('HOUR', T_EXECUTION_LOG.created_at)
        AND m.engine_used = T_EXECUTION_LOG.target_engine
        AND m.status = T_EXECUTION_LOG.status
    )
  GROUP BY DATE_TRUNC('HOUR', created_at), target_engine, status;
END;


-- Add comment before resuming
COMMENT ON TASK TASK_AGGREGATE_METRICS IS 
  'Hourly aggregation of execution logs into metrics table for dashboard performance';

-- Start the task
ALTER TASK TASK_AGGREGATE_METRICS RESUME;

