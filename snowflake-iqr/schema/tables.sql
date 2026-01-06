-- ============================================================================
-- Snowflake Native App: Intelligent Query Router (IQR)
-- Database Schema: Core Tables
-- ============================================================================
-- This script creates the core tables for execution logging, metrics, and
-- metadata caching. All tables are designed for high-performance writes and
-- efficient querying with proper indexing and partitioning.
-- ============================================================================

-- Create application database and schema
CREATE DATABASE IF NOT EXISTS IQR_APP;
CREATE SCHEMA IF NOT EXISTS IQR_APP.APP;

USE SCHEMA IQR_APP.APP;

-- ============================================================================
-- TABLE: T_EXECUTION_LOG
-- Purpose: Immutable append-only log of all query executions
-- Retention: 30 days (time-travel cleanup via scheduled task)
-- PII Protection: No raw SQL stored, only query hash
-- ============================================================================

CREATE TABLE IF NOT EXISTS T_EXECUTION_LOG (
  -- Primary identifiers
  execution_id VARCHAR(36) PRIMARY KEY,
  request_id VARCHAR(36) NOT NULL,
  
  -- User context
  user_role VARCHAR(255) NOT NULL,
  user_name VARCHAR(255),  -- Optional, for audit trail
  
  -- Routing decision
  target_engine VARCHAR(20) NOT NULL,  -- 'DUCKDB' or 'SNOWFLAKE'
  routing_confidence DECIMAL(5,2) NOT NULL,  -- 0-100
  routing_reason VARCHAR(1000) NOT NULL,
  
  -- Query anonymization (PII protection)
  query_hash VARCHAR(64) NOT NULL,  -- SHA256 of query
  query_tables ARRAY,  -- Table names extracted from query
  query_size_estimate INT,  -- Estimated result row count
  
  -- Query characteristics
  has_window_function BOOLEAN NOT NULL DEFAULT FALSE,
  has_large_join BOOLEAN NOT NULL DEFAULT FALSE,
  has_mutation BOOLEAN NOT NULL DEFAULT FALSE,
  has_recursion BOOLEAN NOT NULL DEFAULT FALSE,
  has_complex_aggregation BOOLEAN NOT NULL DEFAULT FALSE,
  dataset_size_mb INT,  -- Total input data size
  
  -- Execution outcome
  status VARCHAR(20) NOT NULL,  -- 'SUCCESS', 'FALLBACK', 'TIMEOUT', 'ERROR'
  fallback_reason VARCHAR(500),  -- Why query was routed to Snowflake
  runtime_seconds DECIMAL(10,3),
  result_rows INT,
  result_size_mb DECIMAL(10,2),
  
  -- Credits and cost
  estimated_credit_saved DECIMAL(10,4),
  actual_credit_used DECIMAL(10,4),
  
  -- Routing rule evaluations (detailed diagnostics)
  rule_1_dataset_size_passed BOOLEAN,
  rule_2_no_window_passed BOOLEAN,
  rule_3_no_large_join_passed BOOLEAN,
  rule_4_read_only_passed BOOLEAN,
  rule_5_simple_ops_passed BOOLEAN,
  rule_6_complete_metadata_passed BOOLEAN,
  
  -- Metadata diagnostics
  metadata_collection_time_ms INT,
  metadata_cache_hit BOOLEAN,
  metadata_freshness_hours INT,
  
  -- DuckDB execution metrics (if routed to DuckDB)
  duckdb_launch_time_ms INT,
  duckdb_data_load_time_ms INT,
  duckdb_execution_time_ms INT,
  duckdb_result_transfer_time_ms INT,
  duckdb_peak_memory_mb INT,
  duckdb_cpu_percent DECIMAL(5,2),
  duckdb_container_id VARCHAR(100),  -- For debugging
  
  -- Fallback diagnostics (if failed)
  fallback_attempt_count INT DEFAULT 0,
  fallback_errors ARRAY,  -- First 5 error messages
  
  -- Snowflake execution (if routed to SF)
  warehouse_used VARCHAR(255),
  
  -- User feedback (future feature)
  user_rating INT,  -- 1-5 stars (optional post-execution)
  user_feedback VARCHAR(1000),  -- Open comment (optional)
  
  -- Cost allocation (for chargeback)
  cost_center VARCHAR(100),
  project_id VARCHAR(100),
  
  -- Compliance
  contains_pii_detected BOOLEAN DEFAULT FALSE,  -- Heuristic check
  data_classification VARCHAR(20),  -- PUBLIC, INTERNAL, CONFIDENTIAL
  
  -- Timestamps
  created_at TIMESTAMP_NTZ NOT NULL DEFAULT CURRENT_TIMESTAMP(),
  updated_at TIMESTAMP_NTZ
);

-- Create indexes for common query patterns
CREATE INDEX IF NOT EXISTS idx_execution_log_user_role 
  ON T_EXECUTION_LOG(user_role, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_execution_log_status 
  ON T_EXECUTION_LOG(status, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_execution_log_engine 
  ON T_EXECUTION_LOG(target_engine, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_execution_log_created 
  ON T_EXECUTION_LOG(created_at DESC);

-- Add clustering for better query performance
ALTER TABLE T_EXECUTION_LOG CLUSTER BY (created_at, user_role);

-- ============================================================================
-- TABLE: T_ROUTING_DECISIONS
-- Purpose: Mirrors T_EXECUTION_LOG but focuses on routing decision logic
-- Used for: Auditing routing rules, ML input (future), rule tuning
-- ============================================================================

CREATE TABLE IF NOT EXISTS T_ROUTING_DECISIONS (
  decision_id VARCHAR(36) PRIMARY KEY,
  execution_id VARCHAR(36) NOT NULL,  -- FK to T_EXECUTION_LOG
  
  -- Decision inputs
  query_hash VARCHAR(64) NOT NULL,
  dataset_size_mb INT,
  query_complexity VARCHAR(20),  -- 'SIMPLE', 'MEDIUM', 'COMPLEX'
  
  -- Rule evaluations (JSON for flexibility)
  rule_evaluations VARIANT,  -- Array of {rule_id, passed, reason}
  
  -- Decision output
  target_engine VARCHAR(20) NOT NULL,
  confidence DECIMAL(5,2) NOT NULL,
  reason VARCHAR(1000) NOT NULL,
  
  -- Metadata used in decision
  metadata_snapshot VARIANT,  -- Snapshot of metadata at decision time
  
  -- Timestamps
  decided_at TIMESTAMP_NTZ NOT NULL DEFAULT CURRENT_TIMESTAMP(),
  
  FOREIGN KEY (execution_id) REFERENCES T_EXECUTION_LOG(execution_id)
);

CREATE INDEX IF NOT EXISTS idx_routing_decisions_execution 
  ON T_ROUTING_DECISIONS(execution_id);

CREATE INDEX IF NOT EXISTS idx_routing_decisions_engine 
  ON T_ROUTING_DECISIONS(target_engine, decided_at DESC);

-- ============================================================================
-- TABLE: T_METRICS
-- Purpose: Hourly aggregated rollup from T_EXECUTION_LOG
-- Used for: Dashboards, quick reporting, trend analysis
-- Cannot contain PII or raw SQL
-- ============================================================================

CREATE TABLE IF NOT EXISTS T_METRICS (
  metric_id VARCHAR(36) PRIMARY KEY,
  
  -- Time dimension
  metric_hour TIMESTAMP_NTZ NOT NULL,
  
  -- Grouping dimensions
  engine_used VARCHAR(20) NOT NULL,  -- 'DUCKDB' or 'SNOWFLAKE'
  status VARCHAR(20) NOT NULL,  -- 'SUCCESS', 'FALLBACK', 'TIMEOUT', 'ERROR'
  
  -- Aggregated metrics
  execution_count INT NOT NULL,
  success_count INT,
  fallback_count INT,
  timeout_count INT,
  error_count INT,
  
  -- Performance metrics
  avg_runtime_seconds DECIMAL(10,3),
  min_runtime_seconds DECIMAL(10,3),
  max_runtime_seconds DECIMAL(10,3),
  p50_runtime_seconds DECIMAL(10,3),
  p95_runtime_seconds DECIMAL(10,3),
  p99_runtime_seconds DECIMAL(10,3),
  
  -- Credit metrics
  total_credits_saved DECIMAL(10,4),
  avg_credit_saved_per_query DECIMAL(10,4),
  
  -- Routing metrics
  avg_confidence DECIMAL(5,2),
  avg_dataset_size_mb DECIMAL(10,2),
  
  -- Cache metrics
  metadata_cache_hit_rate DECIMAL(5,2),  -- Percentage
  
  -- Timestamps
  created_at TIMESTAMP_NTZ NOT NULL DEFAULT CURRENT_TIMESTAMP(),
  
  UNIQUE (metric_hour, engine_used, status)
);

CREATE INDEX IF NOT EXISTS idx_metrics_hour 
  ON T_METRICS(metric_hour DESC);

ALTER TABLE T_METRICS CLUSTER BY (metric_hour);

-- ============================================================================
-- TABLE: T_METADATA_CACHE
-- Purpose: Cache table statistics to avoid repeated INFORMATION_SCHEMA queries
-- TTL: 1 hour (configurable)
-- Invalidation: Manual via SP_REFRESH_METADATA_CACHE() or automatic expiry
-- ============================================================================

CREATE TABLE IF NOT EXISTS T_METADATA_CACHE (
  cache_id VARCHAR(36) PRIMARY KEY,
  
  -- Cache key (unique identifier for table)
  cache_key VARCHAR(500) NOT NULL UNIQUE,  -- {database}:{schema}:{table}
  
  -- Table identification
  database_name VARCHAR(255) NOT NULL,
  schema_name VARCHAR(255) NOT NULL,
  table_name VARCHAR(255) NOT NULL,
  table_type VARCHAR(50),  -- 'BASE TABLE', 'ICEBERG TABLE', 'EXTERNAL TABLE'
  
  -- Table statistics
  table_bytes BIGINT,
  row_count BIGINT,
  avg_row_width INT,  -- Estimated average row size in bytes
  
  -- File statistics (for external tables)
  file_count INT,
  total_file_size_bytes BIGINT,
  
  -- Cache metadata
  cached_at TIMESTAMP_NTZ NOT NULL DEFAULT CURRENT_TIMESTAMP(),
  valid_until TIMESTAMP_NTZ NOT NULL,
  source VARCHAR(50) NOT NULL,  -- 'INFORMATION_SCHEMA' or 'TABLE_STORAGE_METRICS'
  
  -- Freshness tracking
  last_table_modified_at TIMESTAMP_NTZ,
  is_stale BOOLEAN DEFAULT FALSE,
  
  -- Timestamps
  created_at TIMESTAMP_NTZ NOT NULL DEFAULT CURRENT_TIMESTAMP(),
  updated_at TIMESTAMP_NTZ
);

CREATE INDEX IF NOT EXISTS idx_metadata_cache_key 
  ON T_METADATA_CACHE(cache_key);

CREATE INDEX IF NOT EXISTS idx_metadata_cache_valid 
  ON T_METADATA_CACHE(valid_until DESC);

CREATE INDEX IF NOT EXISTS idx_metadata_cache_table 
  ON T_METADATA_CACHE(database_name, schema_name, table_name);

-- ============================================================================
-- TABLE: T_CONFIG
-- Purpose: Store runtime configuration (loaded from YAML)
-- Allows dynamic configuration updates without redeployment
-- ============================================================================

CREATE TABLE IF NOT EXISTS T_CONFIG (
  config_id VARCHAR(36) PRIMARY KEY,
  
  -- Configuration key (dot-notation path)
  config_key VARCHAR(255) NOT NULL UNIQUE,  -- e.g., 'routing.rules.dataset_size_mb'
  
  -- Configuration value (stored as VARIANT for flexibility)
  config_value VARIANT NOT NULL,
  
  -- Value type (for validation)
  value_type VARCHAR(20) NOT NULL,  -- 'INT', 'FLOAT', 'STRING', 'BOOLEAN', 'ARRAY', 'OBJECT'
  
  -- Metadata
  description VARCHAR(1000),
  default_value VARIANT,
  min_value VARIANT,
  max_value VARIANT,
  
  -- Versioning
  version INT NOT NULL DEFAULT 1,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  
  -- Timestamps
  created_at TIMESTAMP_NTZ NOT NULL DEFAULT CURRENT_TIMESTAMP(),
  updated_at TIMESTAMP_NTZ,
  updated_by VARCHAR(255)
);

CREATE INDEX IF NOT EXISTS idx_config_key 
  ON T_CONFIG(config_key);

CREATE INDEX IF NOT EXISTS idx_config_active 
  ON T_CONFIG(is_active);

-- ============================================================================
-- TABLE: T_AUDIT_LOG
-- Purpose: Audit trail for security-sensitive operations
-- Tracks: View accesses, config changes, admin actions
-- ============================================================================

CREATE TABLE IF NOT EXISTS T_AUDIT_LOG (
  audit_id VARCHAR(36) PRIMARY KEY,
  
  -- Event details
  event_type VARCHAR(50) NOT NULL,  -- 'VIEW_ACCESS', 'CONFIG_CHANGE', 'ADMIN_ACTION'
  event_action VARCHAR(100) NOT NULL,  -- Specific action taken
  
  -- User context
  user_role VARCHAR(255) NOT NULL,
  user_name VARCHAR(255),
  session_id VARCHAR(100),
  
  -- Resource accessed
  resource_type VARCHAR(50),  -- 'VIEW', 'TABLE', 'PROCEDURE', 'CONFIG'
  resource_name VARCHAR(500),
  
  -- Change details (for config changes)
  old_value VARIANT,
  new_value VARIANT,
  
  -- Result
  status VARCHAR(20) NOT NULL,  -- 'SUCCESS', 'DENIED', 'ERROR'
  error_message VARCHAR(1000),
  
  -- Timestamps
  event_timestamp TIMESTAMP_NTZ NOT NULL DEFAULT CURRENT_TIMESTAMP()
);

CREATE INDEX IF NOT EXISTS idx_audit_log_timestamp 
  ON T_AUDIT_LOG(event_timestamp DESC);

CREATE INDEX IF NOT EXISTS idx_audit_log_user 
  ON T_AUDIT_LOG(user_role, event_timestamp DESC);

CREATE INDEX IF NOT EXISTS idx_audit_log_event_type 
  ON T_AUDIT_LOG(event_type, event_timestamp DESC);

ALTER TABLE T_AUDIT_LOG CLUSTER BY (event_timestamp);

-- ============================================================================
-- Comments for documentation
-- ============================================================================

COMMENT ON TABLE T_EXECUTION_LOG IS 'Immutable append-only log of all query executions with PII protection';
COMMENT ON TABLE T_ROUTING_DECISIONS IS 'Detailed routing decision logic for analysis and ML training';
COMMENT ON TABLE T_METRICS IS 'Hourly aggregated metrics for dashboards and reporting';
COMMENT ON TABLE T_METADATA_CACHE IS '1-hour TTL cache of table statistics to reduce INFORMATION_SCHEMA load';
COMMENT ON TABLE T_CONFIG IS 'Runtime configuration loaded from YAML with versioning support';
COMMENT ON TABLE T_AUDIT_LOG IS 'Security audit trail for sensitive operations';

-- ============================================================================
-- Grant permissions to application roles (will be refined in security/grants.sql)
-- ============================================================================

-- Admin role gets full access
GRANT ALL ON TABLE T_EXECUTION_LOG TO ROLE IQR_ADMIN_ROLE;
GRANT ALL ON TABLE T_ROUTING_DECISIONS TO ROLE IQR_ADMIN_ROLE;
GRANT ALL ON TABLE T_METRICS TO ROLE IQR_ADMIN_ROLE;
GRANT ALL ON TABLE T_METADATA_CACHE TO ROLE IQR_ADMIN_ROLE;
GRANT ALL ON TABLE T_CONFIG TO ROLE IQR_ADMIN_ROLE;
GRANT ALL ON TABLE T_AUDIT_LOG TO ROLE IQR_ADMIN_ROLE;

-- User role gets read-only access to own data (enforced via views)
-- No direct table access for users

-- Viewer role gets read-only access to aggregated metrics only
GRANT SELECT ON TABLE T_METRICS TO ROLE IQR_VIEWER_ROLE;
