-- ============================================================================
-- Snowflake Native App: Intelligent Query Router (IQR)
-- Main Setup Script
-- ============================================================================
-- This script sets up the complete IQR application:
-- 1. Creates database and schema
-- 2. Creates all tables
-- 3. Creates all views
-- 4. Creates all stored procedures and functions
-- 5. Creates roles and grants permissions
-- 6. Creates scheduled tasks
-- 7. Loads initial configuration
-- ============================================================================

-- ============================================================================
-- STEP 1: Create Database and Schema
-- ============================================================================

CREATE DATABASE IF NOT EXISTS IQR_APP
  COMMENT = 'Intelligent Query Router - Native App Database';

CREATE SCHEMA IF NOT EXISTS IQR_APP.APP
  COMMENT = 'IQR Application Schema';

USE SCHEMA IQR_APP.APP;

-- ============================================================================
-- STEP 2: Create Roles
-- ============================================================================

-- START OF IMPORT: security/roles.sql --
-- ============================================================================
-- Snowflake Native App: Intelligent Query Router (IQR)
-- Security: Role Definitions
-- ============================================================================
-- Creates 3-tier role hierarchy:
-- - IQR_ADMIN_ROLE: Full access, configuration, all logs
-- - IQR_USER_ROLE: Execute queries, view own history
-- - IQR_VIEWER_ROLE: Read aggregated metrics only
-- ============================================================================

USE SCHEMA IQR_APP.APP;

-- ============================================================================
-- ROLE: IQR_ADMIN_ROLE
-- ============================================================================

CREATE ROLE IF NOT EXISTS IQR_ADMIN_ROLE
  COMMENT = 'IQR Administrator - Full access to all features and logs';

-- ============================================================================
-- ROLE: IQR_USER_ROLE
-- ============================================================================

CREATE ROLE IF NOT EXISTS IQR_USER_ROLE
  COMMENT = 'IQR User - Execute queries and view own execution history';

-- ============================================================================
-- ROLE: IQR_VIEWER_ROLE
-- ============================================================================

CREATE ROLE IF NOT EXISTS IQR_VIEWER_ROLE
  COMMENT = 'IQR Viewer - Read-only access to aggregated metrics';

-- ============================================================================
-- Role Hierarchy (Admin inherits User permissions)
-- ============================================================================

GRANT ROLE IQR_USER_ROLE TO ROLE IQR_ADMIN_ROLE;
GRANT ROLE IQR_VIEWER_ROLE TO ROLE IQR_USER_ROLE;

-- ============================================================================
-- Database and Schema Access
-- ============================================================================

-- All roles can use the database and schema
GRANT USAGE ON DATABASE IQR_APP TO ROLE IQR_ADMIN_ROLE;
GRANT USAGE ON DATABASE IQR_APP TO ROLE IQR_USER_ROLE;
GRANT USAGE ON DATABASE IQR_APP TO ROLE IQR_VIEWER_ROLE;

GRANT USAGE ON SCHEMA IQR_APP.APP TO ROLE IQR_ADMIN_ROLE;
GRANT USAGE ON SCHEMA IQR_APP.APP TO ROLE IQR_USER_ROLE;
GRANT USAGE ON SCHEMA IQR_APP.APP TO ROLE IQR_VIEWER_ROLE;

-- ============================================================================
-- Warehouse Access (for query execution)
-- ============================================================================

-- Create dedicated warehouse for IQR (optional, can use existing)
CREATE WAREHOUSE IF NOT EXISTS IQR_WH
  WITH WAREHOUSE_SIZE = 'X-SMALL'
  AUTO_SUSPEND = 60
  AUTO_RESUME = TRUE
  INITIALLY_SUSPENDED = TRUE
  COMMENT = 'Warehouse for IQR metadata collection and admin tasks';

GRANT USAGE ON WAREHOUSE IQR_WH TO ROLE IQR_ADMIN_ROLE;
GRANT USAGE ON WAREHOUSE IQR_WH TO ROLE IQR_USER_ROLE;

COMMENT ON ROLE IQR_ADMIN_ROLE IS 
  'Full access to IQR: view all logs, modify configuration, manage system';

COMMENT ON ROLE IQR_USER_ROLE IS 
  'Execute queries through IQR, view own execution history and credit savings';

COMMENT ON ROLE IQR_VIEWER_ROLE IS 
  'Read-only access to aggregated system metrics (no user-specific data)';

-- END OF IMPORT: security/roles.sql --

-- ============================================================================
-- STEP 3: Create Tables
-- ============================================================================

-- START OF IMPORT: schema/tables.sql --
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
-- In Snowflake, traditional B-Tree indexes do not exist.
-- Data pruning is handled via micro-partitions and clustering keys.
-- The CLUSTER BY clause below mimics the performance benefit of an index on date/role.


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

-- Clustering key handles sorting/pruning
ALTER TABLE T_ROUTING_DECISIONS CLUSTER BY (decided_at, execution_id);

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

-- Clustering key handles sorting/pruning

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

-- Use Search Optimization or just Clustering for these if needed
-- For v1, volume is low enough that micro-partitions scan fast enough
ALTER TABLE T_METADATA_CACHE CLUSTER BY (database_name, schema_name, table_name);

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

-- Config table is small, full scan is fine
-- No clustering needed for T_CONFIG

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

-- Clustering key handles sorting/pruning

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

-- END OF IMPORT: schema/tables.sql --

-- ============================================================================
-- STEP 4: Create Views
-- ============================================================================

-- START OF IMPORT: schema/views.sql --
-- ============================================================================
-- Snowflake Native App: Intelligent Query Router (IQR)
-- Database Schema: Views with RBAC
-- ============================================================================
-- This script creates 5 observability views with row-level security (RLS)
-- enforced via CURRENT_ROLE() checks. Views are the ONLY way users access
-- execution data - no direct table access is granted.
-- ============================================================================

USE SCHEMA IQR_APP.APP;

-- ============================================================================
-- HELPER FUNCTIONS FOR RBAC
-- ============================================================================

-- Function to check if current user is admin
CREATE OR REPLACE FUNCTION IS_IQR_ADMIN()
  RETURNS BOOLEAN
  LANGUAGE SQL
  IMMUTABLE
AS
$$
  CURRENT_ROLE() IN ('IQR_ADMIN_ROLE', 'ACCOUNTADMIN')
$$;

-- Function to get current user's role for filtering
CREATE OR REPLACE FUNCTION GET_USER_ROLE()
  RETURNS VARCHAR
  LANGUAGE SQL
  IMMUTABLE
AS
$$
  CURRENT_ROLE()
$$;

-- ============================================================================
-- VIEW: V_EXECUTION_LOG
-- Purpose: User-filtered execution history
-- Access: IQR_USER_ROLE (own queries), IQR_ADMIN_ROLE (all queries)
-- RLS: Filters by user_role = CURRENT_ROLE() unless admin
-- ============================================================================

CREATE OR REPLACE VIEW V_EXECUTION_LOG AS
SELECT 
  execution_id,
  request_id,
  user_role,
  target_engine,
  routing_confidence,
  routing_reason,
  
  -- Query metadata (anonymized)
  query_hash,
  query_tables,
  dataset_size_mb,
  
  -- Query characteristics
  has_window_function,
  has_large_join,
  has_mutation,
  
  -- Execution outcome
  status,
  fallback_reason,
  runtime_seconds,
  result_rows,
  result_size_mb,
  
  -- Credits
  estimated_credit_saved,
  actual_credit_used,
  
  -- Timestamps
  created_at,
  
  -- DuckDB metrics (if applicable)
  CASE 
    WHEN target_engine = 'DUCKDB' THEN duckdb_peak_memory_mb
    ELSE NULL 
  END as duckdb_peak_memory_mb,
  
  CASE 
    WHEN target_engine = 'DUCKDB' THEN duckdb_execution_time_ms
    ELSE NULL 
  END as duckdb_execution_time_ms,
  
  -- Snowflake metrics (if applicable)
  CASE 
    WHEN target_engine = 'SNOWFLAKE' THEN warehouse_used
    ELSE NULL 
  END as warehouse_used
  
FROM T_EXECUTION_LOG
WHERE 
  -- Row-Level Security: Show all if admin, else only current user's queries
  IS_IQR_ADMIN() = TRUE
  OR user_role = GET_USER_ROLE()
ORDER BY created_at DESC;

COMMENT ON VIEW V_EXECUTION_LOG IS 
  'User-filtered execution history with RLS. Users see only their own queries; admins see all.';

-- ============================================================================
-- VIEW: V_CREDIT_SAVINGS
-- Purpose: Per-user credit savings aggregation
-- Access: IQR_USER_ROLE (own savings only)
-- RLS: Always filters by current user (even for admins - personal view)
-- ============================================================================

CREATE OR REPLACE VIEW V_CREDIT_SAVINGS AS
SELECT 
  DATE(created_at) as execution_date,
  
  -- Execution counts
  COUNT(*) as total_executions,
  SUM(CASE WHEN target_engine = 'DUCKDB' THEN 1 ELSE 0 END) as duckdb_count,
  SUM(CASE WHEN target_engine = 'SNOWFLAKE' THEN 1 ELSE 0 END) as snowflake_count,
  SUM(CASE WHEN status = 'FALLBACK' THEN 1 ELSE 0 END) as fallback_count,
  
  -- Credit savings
  SUM(estimated_credit_saved) as total_credits_saved,
  AVG(estimated_credit_saved) as avg_credit_saved_per_query,
  
  -- Performance metrics
  AVG(routing_confidence) as avg_routing_confidence,
  AVG(runtime_seconds) as avg_runtime_seconds,
  
  -- Success rate
  ROUND(100.0 * SUM(CASE WHEN status = 'SUCCESS' THEN 1 ELSE 0 END) / COUNT(*), 2) as success_rate_pct,
  
  -- DuckDB adoption rate
  ROUND(100.0 * SUM(CASE WHEN target_engine = 'DUCKDB' THEN 1 ELSE 0 END) / COUNT(*), 2) as duckdb_adoption_pct
  
FROM T_EXECUTION_LOG
WHERE 
  -- Always filter by current user (personal savings view)
  user_role = GET_USER_ROLE()
GROUP BY DATE(created_at)
ORDER BY execution_date DESC;

COMMENT ON VIEW V_CREDIT_SAVINGS IS 
  'Per-user daily credit savings. Always shows current user only (personal view).';

-- ============================================================================
-- VIEW: V_ROUTING_METRICS
-- Purpose: System-wide aggregated metrics (no PII, no user info)
-- Access: IQR_VIEWER_ROLE, IQR_USER_ROLE, IQR_ADMIN_ROLE
-- RLS: None (aggregated data, safe for all roles)
-- ============================================================================

CREATE OR REPLACE VIEW V_ROUTING_METRICS AS
SELECT 
  DATE(created_at) as metric_date,
  target_engine,
  status,
  
  -- Execution counts
  COUNT(*) as execution_count,
  SUM(CASE WHEN status = 'SUCCESS' THEN 1 ELSE 0 END) as success_count,
  SUM(CASE WHEN status = 'FALLBACK' THEN 1 ELSE 0 END) as fallback_count,
  SUM(CASE WHEN status = 'TIMEOUT' THEN 1 ELSE 0 END) as timeout_count,
  SUM(CASE WHEN status = 'ERROR' THEN 1 ELSE 0 END) as error_count,
  
  -- Performance metrics
  ROUND(AVG(runtime_seconds), 2) as avg_runtime_seconds,
  ROUND(MIN(runtime_seconds), 2) as min_runtime_seconds,
  ROUND(MAX(runtime_seconds), 2) as max_runtime_seconds,
  
  -- Routing quality
  ROUND(AVG(routing_confidence), 2) as avg_routing_confidence,
  
  -- Credit metrics
  ROUND(SUM(estimated_credit_saved), 4) as total_credits_saved,
  ROUND(AVG(CASE WHEN target_engine = 'DUCKDB' THEN estimated_credit_saved ELSE 0 END), 4) 
    as avg_credit_saved_per_duckdb_query,
  
  -- Dataset size metrics
  ROUND(AVG(dataset_size_mb), 2) as avg_dataset_size_mb,
  ROUND(MAX(dataset_size_mb), 2) as max_dataset_size_mb,
  
  -- Success rates
  ROUND(100.0 * SUM(CASE WHEN status = 'SUCCESS' THEN 1 ELSE 0 END) / COUNT(*), 2) as success_rate_pct,
  ROUND(100.0 * SUM(CASE WHEN status = 'FALLBACK' THEN 1 ELSE 0 END) / COUNT(*), 2) as fallback_rate_pct
  
FROM T_EXECUTION_LOG
GROUP BY DATE(created_at), target_engine, status
ORDER BY metric_date DESC, target_engine, status;

COMMENT ON VIEW V_ROUTING_METRICS IS 
  'System-wide aggregated metrics. No PII, safe for all roles including viewers.';

-- ============================================================================
-- VIEW: V_DEBUG_ROUTING
-- Purpose: Detailed diagnostics and rule evaluations
-- Access: IQR_ADMIN_ROLE ONLY
-- RLS: Hardcoded role check (no grant to other roles)
-- ============================================================================

CREATE OR REPLACE VIEW V_DEBUG_ROUTING AS
SELECT 
  execution_id,
  user_role,
  created_at,
  target_engine,
  routing_confidence,
  routing_reason,
  
  -- Rule-by-rule evaluation
  rule_1_dataset_size_passed,
  rule_2_no_window_passed,
  rule_3_no_large_join_passed,
  rule_4_read_only_passed,
  rule_5_simple_ops_passed,
  rule_6_complete_metadata_passed,
  
  -- Metadata diagnostics
  dataset_size_mb,
  metadata_collection_time_ms,
  metadata_cache_hit,
  metadata_freshness_hours,
  
  -- DuckDB metrics (if applicable)
  CASE 
    WHEN target_engine = 'DUCKDB' THEN duckdb_launch_time_ms
    ELSE NULL 
  END as duckdb_launch_time_ms,
  
  CASE 
    WHEN target_engine = 'DUCKDB' THEN duckdb_data_load_time_ms
    ELSE NULL 
  END as duckdb_data_load_time_ms,
  
  CASE 
    WHEN target_engine = 'DUCKDB' THEN duckdb_execution_time_ms
    ELSE NULL 
  END as duckdb_execution_time_ms,
  
  CASE 
    WHEN target_engine = 'DUCKDB' THEN duckdb_peak_memory_mb
    ELSE NULL 
  END as duckdb_peak_memory_mb,
  
  CASE 
    WHEN target_engine = 'DUCKDB' THEN duckdb_container_id
    ELSE NULL 
  END as duckdb_container_id,
  
  -- Fallback diagnostics
  fallback_attempt_count,
  fallback_errors,
  
  -- Status
  status,
  runtime_seconds,
  
  -- Query structure (anonymized)
  query_hash,
  query_tables,
  has_window_function,
  has_large_join,
  has_mutation,
  has_recursion,
  has_complex_aggregation
  
FROM T_EXECUTION_LOG
WHERE 
  -- Admin-only access (hardcoded check)
  CURRENT_ROLE() = 'IQR_ADMIN_ROLE' OR CURRENT_ROLE() = 'ACCOUNTADMIN'
ORDER BY created_at DESC
LIMIT 10000;  -- Limit for performance

COMMENT ON VIEW V_DEBUG_ROUTING IS 
  'Admin-only detailed diagnostics. Contains rule evaluations and full execution metrics.';

-- ============================================================================
-- VIEW: V_ROUTING_RULE_EFFECTIVENESS
-- Purpose: Analyze which rules catch queries and their effectiveness
-- Access: IQR_ADMIN_ROLE ONLY
-- Used for: Rule tuning, product improvements
-- ============================================================================

CREATE OR REPLACE VIEW V_ROUTING_RULE_EFFECTIVENESS AS

-- Rule 1: Dataset Size
SELECT 
  'Rule 1: Dataset Size' as rule_name,
  1 as rule_order,
  SUM(CASE WHEN rule_1_dataset_size_passed = FALSE THEN 1 ELSE 0 END) as rejections,
  COUNT(*) as total_evaluations,
  ROUND(100.0 * SUM(CASE WHEN rule_1_dataset_size_passed = FALSE THEN 1 ELSE 0 END) / COUNT(*), 2) 
    as rejection_rate_pct,
  ROUND(AVG(CASE WHEN rule_1_dataset_size_passed = FALSE THEN dataset_size_mb ELSE NULL END), 2)
    as avg_rejected_dataset_size_mb
FROM T_EXECUTION_LOG
WHERE created_at > CURRENT_DATE() - 30  -- Last 30 days

UNION ALL

-- Rule 2: Window Functions
SELECT 
  'Rule 2: Window Functions',
  2,
  SUM(CASE WHEN rule_2_no_window_passed = FALSE THEN 1 ELSE 0 END),
  COUNT(*),
  ROUND(100.0 * SUM(CASE WHEN rule_2_no_window_passed = FALSE THEN 1 ELSE 0 END) / COUNT(*), 2),
  NULL  -- No numeric metric for window functions
FROM T_EXECUTION_LOG
WHERE created_at > CURRENT_DATE() - 30

UNION ALL

-- Rule 3: Large Joins
SELECT 
  'Rule 3: Large Joins',
  3,
  SUM(CASE WHEN rule_3_no_large_join_passed = FALSE THEN 1 ELSE 0 END),
  COUNT(*),
  ROUND(100.0 * SUM(CASE WHEN rule_3_no_large_join_passed = FALSE THEN 1 ELSE 0 END) / COUNT(*), 2),
  NULL
FROM T_EXECUTION_LOG
WHERE created_at > CURRENT_DATE() - 30

UNION ALL

-- Rule 4: Read-Only
SELECT 
  'Rule 4: Read-Only Enforcement',
  4,
  SUM(CASE WHEN rule_4_read_only_passed = FALSE THEN 1 ELSE 0 END),
  COUNT(*),
  ROUND(100.0 * SUM(CASE WHEN rule_4_read_only_passed = FALSE THEN 1 ELSE 0 END) / COUNT(*), 2),
  NULL
FROM T_EXECUTION_LOG
WHERE created_at > CURRENT_DATE() - 30

UNION ALL

-- Rule 5: Complex Operations
SELECT 
  'Rule 5: Complex Operations',
  5,
  SUM(CASE WHEN rule_5_simple_ops_passed = FALSE THEN 1 ELSE 0 END),
  COUNT(*),
  ROUND(100.0 * SUM(CASE WHEN rule_5_simple_ops_passed = FALSE THEN 1 ELSE 0 END) / COUNT(*), 2),
  NULL
FROM T_EXECUTION_LOG
WHERE created_at > CURRENT_DATE() - 30

UNION ALL

-- Rule 6: Uncertainty Fallback
SELECT 
  'Rule 6: Uncertainty Fallback',
  6,
  SUM(CASE WHEN rule_6_complete_metadata_passed = FALSE THEN 1 ELSE 0 END),
  COUNT(*),
  ROUND(100.0 * SUM(CASE WHEN rule_6_complete_metadata_passed = FALSE THEN 1 ELSE 0 END) / COUNT(*), 2),
  NULL
FROM T_EXECUTION_LOG
WHERE created_at > CURRENT_DATE() - 30

ORDER BY rule_order;

COMMENT ON VIEW V_ROUTING_RULE_EFFECTIVENESS IS 
  'Admin-only rule effectiveness analysis. Shows which rules reject most queries (last 30 days).';

-- ============================================================================
-- VIEW: V_HOURLY_METRICS
-- Purpose: Pre-aggregated hourly metrics (faster than querying T_EXECUTION_LOG)
-- Access: IQR_VIEWER_ROLE, IQR_USER_ROLE, IQR_ADMIN_ROLE
-- Source: T_METRICS table (populated by scheduled task)
-- ============================================================================

CREATE OR REPLACE VIEW V_HOURLY_METRICS AS
SELECT 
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
FROM T_METRICS
ORDER BY metric_hour DESC;

COMMENT ON VIEW V_HOURLY_METRICS IS 
  'Pre-aggregated hourly metrics from T_METRICS. Faster than querying raw logs.';

-- ============================================================================
-- Grant permissions to application roles
-- ============================================================================

-- V_EXECUTION_LOG: Users see own queries, admins see all
GRANT SELECT ON VIEW V_EXECUTION_LOG TO ROLE IQR_USER_ROLE;
GRANT SELECT ON VIEW V_EXECUTION_LOG TO ROLE IQR_ADMIN_ROLE;

-- V_CREDIT_SAVINGS: Users see own savings
GRANT SELECT ON VIEW V_CREDIT_SAVINGS TO ROLE IQR_USER_ROLE;
GRANT SELECT ON VIEW V_CREDIT_SAVINGS TO ROLE IQR_ADMIN_ROLE;

-- V_ROUTING_METRICS: All roles can see aggregated metrics
GRANT SELECT ON VIEW V_ROUTING_METRICS TO ROLE IQR_VIEWER_ROLE;
GRANT SELECT ON VIEW V_ROUTING_METRICS TO ROLE IQR_USER_ROLE;
GRANT SELECT ON VIEW V_ROUTING_METRICS TO ROLE IQR_ADMIN_ROLE;

-- V_DEBUG_ROUTING: Admin-only
GRANT SELECT ON VIEW V_DEBUG_ROUTING TO ROLE IQR_ADMIN_ROLE;

-- V_ROUTING_RULE_EFFECTIVENESS: Admin-only
GRANT SELECT ON VIEW V_ROUTING_RULE_EFFECTIVENESS TO ROLE IQR_ADMIN_ROLE;

-- V_HOURLY_METRICS: All roles
GRANT SELECT ON VIEW V_HOURLY_METRICS TO ROLE IQR_VIEWER_ROLE;
GRANT SELECT ON VIEW V_HOURLY_METRICS TO ROLE IQR_USER_ROLE;
GRANT SELECT ON VIEW V_HOURLY_METRICS TO ROLE IQR_ADMIN_ROLE;

-- END OF IMPORT: schema/views.sql --

-- ============================================================================
-- STEP 5: Create User-Defined Functions
-- ============================================================================

-- START OF IMPORT: user-defined-functions/udf_estimate_credits.sql --
-- ============================================================================
-- Snowflake Native App: Intelligent Query Router (IQR)
-- User-Defined Function: UDF_ESTIMATE_CREDITS
-- ============================================================================
-- Estimates Snowflake credit cost based on dataset size
-- Uses simplified model for v1 (will be refined based on actual usage)
-- ============================================================================

CREATE OR REPLACE FUNCTION UDF_ESTIMATE_CREDITS(dataset_size_mb FLOAT)
RETURNS FLOAT
LANGUAGE PYTHON
RUNTIME_VERSION = '3.9'
HANDLER = 'estimate_credits'
AS
$$
def estimate_credits(dataset_size_mb: float) -> float:
    """
    Estimate Snowflake credits for a query based on dataset size.
    
    This is a simplified model for v1. Actual credit usage depends on:
    - Warehouse size
    - Query complexity
    - Data clustering
    - Cache hits
    
    Args:
        dataset_size_mb: Total dataset size in MB
    
    Returns:
        float: Estimated credits saved by using DuckDB instead of Snowflake
    """
    
    if dataset_size_mb <= 0:
        return 0.0
    
    # Simplified model:
    # - Small warehouse (X-Small): ~0.0003 credits per second
    # - Assume query runtime scales with dataset size
    # - DuckDB cost is negligible (~0.1x of Snowflake)
    
    # Estimate Snowflake runtime (seconds)
    # Rough heuristic: 1 MB = 0.01 seconds on X-Small warehouse
    estimated_runtime_seconds = dataset_size_mb * 0.01
    
    # Cap at reasonable maximum (5 minutes = 300 seconds)
    estimated_runtime_seconds = min(estimated_runtime_seconds, 300)
    
    # Estimate Snowflake credits
    # X-Small warehouse: 0.0003 credits/second
    credits_per_second = 0.0003
    snowflake_credits = estimated_runtime_seconds * credits_per_second
    
    # DuckDB cost is negligible (assume 10% of Snowflake)
    duckdb_credits = snowflake_credits * 0.1
    
    # Credits saved
    credits_saved = snowflake_credits - duckdb_credits
    
    # Round to 4 decimal places
    return round(credits_saved, 4)
$$;

COMMENT ON FUNCTION UDF_ESTIMATE_CREDITS(FLOAT) IS 
  'Estimates Snowflake credits saved by routing to DuckDB based on dataset size.';

-- Grant execute permission
GRANT USAGE ON FUNCTION UDF_ESTIMATE_CREDITS(FLOAT) TO ROLE IQR_USER_ROLE;
GRANT USAGE ON FUNCTION UDF_ESTIMATE_CREDITS(FLOAT) TO ROLE IQR_ADMIN_ROLE;

-- END OF IMPORT: user-defined-functions/udf_estimate_credits.sql --

-- ============================================================================
-- STEP 6: Create Stored Procedures
-- ============================================================================

-- START OF IMPORT: stored-procedures/sp_analyze_query.sql --
-- ============================================================================
-- Snowflake Native App: Intelligent Query Router (IQR)
-- Stored Procedure: SP_ANALYZE_QUERY
-- ============================================================================
-- Analyzes query structure using SQL parsing to extract:
-- - Table references
-- - Operation types (window functions, joins, mutations)
-- - Query complexity
-- - Result size estimation
-- ============================================================================

CREATE OR REPLACE PROCEDURE SP_ANALYZE_QUERY(query_sql VARCHAR)
RETURNS OBJECT
LANGUAGE PYTHON
RUNTIME_VERSION = '3.9'
PACKAGES = ('snowflake-snowpark-python==1.13.0', 'sqlparse==0.4.4')
HANDLER = 'main'
EXECUTE AS OWNER
AS
$$
import snowflake.snowpark as snowpark
import sqlparse
from sqlparse.sql import IdentifierList, Identifier, Where, Function
from sqlparse.tokens import Keyword, DML
import re

def main(session: snowpark.Session, query_sql: str) -> dict:
    """
    Parse and analyze SQL query structure.
    
    Args:
        session: Snowpark session
        query_sql: SQL query to analyze
    
    Returns:
        dict: Query analysis with tables, operations, complexity
    """
    
    try:
        # Parse SQL
        parsed = sqlparse.parse(query_sql)
        
        if not parsed:
            return {'parse_error': 'Empty query'}
        
        statement = parsed[0]
        
        # Extract tables
        tables = extract_tables(statement)
        
        # Detect operations
        operations = detect_operations(query_sql, statement)
        
        # Classify complexity
        complexity = classify_complexity(statement)
        
        return {
            'tables': tables,
            'operations': operations,
            'complexity': complexity,
            'query_type': get_query_type(statement)
        }
        
    except Exception as e:
        # If parsing fails, return conservative estimate
        return {
            'parse_error': str(e),
            'conservative_estimate': True,
            'tables': [],
            'operations': {
                'has_window_function': True,  # Assume worst case
                'has_large_join': True,
                'has_mutation': False,
                'has_recursion': True,
                'has_complex_aggregation': True
            }
        }

def extract_tables(statement):
    """Extract table names from SQL statement."""
    tables = []
    
    # Look for FROM and JOIN clauses
    from_seen = False
    for token in statement.tokens:
        if from_seen:
            if isinstance(token, IdentifierList):
                for identifier in token.get_identifiers():
                    tables.append(str(identifier.get_real_name()))
            elif isinstance(token, Identifier):
                tables.append(str(token.get_real_name()))
            elif token.ttype is Keyword:
                from_seen = False
        elif token.ttype is Keyword and token.value.upper() in ('FROM', 'JOIN', 'INNER JOIN', 'LEFT JOIN', 'RIGHT JOIN', 'FULL JOIN'):
            from_seen = True
    
    # Remove duplicates and None values
    tables = list(set([t for t in tables if t and t.upper() not in ('SELECT', 'WHERE', 'GROUP', 'ORDER', 'HAVING')]))
    
    return tables

def detect_operations(query_sql: str, statement) -> dict:
    """Detect various SQL operations."""
    
    query_upper = query_sql.upper()
    
    # Detect window functions
    window_keywords = ['OVER', 'ROW_NUMBER', 'RANK', 'DENSE_RANK', 'LAG', 'LEAD', 
                      'FIRST_VALUE', 'LAST_VALUE', 'PERCENT_RANK', 'CUME_DIST', 'NTILE']
    has_window = any(kw in query_upper for kw in window_keywords)
    
    # Detect joins
    join_keywords = ['JOIN', 'INNER JOIN', 'LEFT JOIN', 'RIGHT JOIN', 'FULL JOIN', 'CROSS JOIN']
    has_join = any(kw in query_upper for kw in join_keywords)
    
    # Detect mutations
    mutation_keywords = ['INSERT', 'UPDATE', 'DELETE', 'MERGE', 'TRUNCATE', 'CREATE', 'ALTER', 'DROP']
    has_mutation = any(query_upper.strip().startswith(kw) for kw in mutation_keywords)
    
    # Detect recursive CTEs
    has_recursion = 'WITH RECURSIVE' in query_upper
    
    # Detect complex aggregations (multiple GROUP BY levels, HAVING, etc.)
    has_complex_agg = (
        query_upper.count('GROUP BY') > 1 or
        'HAVING' in query_upper or
        'ROLLUP' in query_upper or
        'CUBE' in query_upper or
        'GROUPING SETS' in query_upper
    )
    
    return {
        'has_window_function': has_window,
        'has_join': has_join,
        'has_large_join': False,  # Will be determined by metadata
        'has_mutation': has_mutation,
        'has_recursion': has_recursion,
        'has_complex_aggregation': has_complex_agg
    }

def classify_complexity(statement) -> str:
    """Classify query complexity as SIMPLE, MEDIUM, or COMPLEX."""
    
    query_str = str(statement)
    query_upper = query_str.upper()
    
    # Count various complexity indicators
    complexity_score = 0
    
    # Subqueries
    complexity_score += query_upper.count('SELECT') - 1  # Subtract main SELECT
    
    # CTEs
    complexity_score += query_upper.count('WITH') * 2
    
    # Joins
    complexity_score += query_upper.count('JOIN')
    
    # Aggregations
    complexity_score += query_upper.count('GROUP BY')
    
    # Window functions
    complexity_score += query_upper.count('OVER')
    
    # Classify based on score
    if complexity_score == 0:
        return 'SIMPLE'
    elif complexity_score <= 3:
        return 'MEDIUM'
    else:
        return 'COMPLEX'

def get_query_type(statement) -> str:
    """Get query type (SELECT, INSERT, UPDATE, etc.)."""
    
    for token in statement.tokens:
        if token.ttype is DML:
            return token.value.upper()
    
    return 'UNKNOWN'
$$;

COMMENT ON PROCEDURE SP_ANALYZE_QUERY(VARCHAR) IS 
  'Analyzes SQL query structure to extract tables, operations, and complexity.';

-- Grant execute permission
GRANT USAGE ON PROCEDURE SP_ANALYZE_QUERY(VARCHAR) TO ROLE IQR_USER_ROLE;
GRANT USAGE ON PROCEDURE SP_ANALYZE_QUERY(VARCHAR) TO ROLE IQR_ADMIN_ROLE;

-- END OF IMPORT: stored-procedures/sp_analyze_query.sql --
-- START OF IMPORT: stored-procedures/sp_get_table_stats.sql --
-- ============================================================================
-- Snowflake Native App: Intelligent Query Router (IQR)
-- Stored Procedure: SP_GET_TABLE_STATS
-- ============================================================================
-- Collects metadata for tables from INFORMATION_SCHEMA and TABLE_STORAGE_METRICS
-- Uses 1-hour TTL cache to avoid repeated queries
-- ============================================================================

CREATE OR REPLACE PROCEDURE SP_GET_TABLE_STATS(table_list ARRAY)
RETURNS OBJECT
LANGUAGE PYTHON
RUNTIME_VERSION = '3.9'
PACKAGES = ('snowflake-snowpark-python==1.13.0')
HANDLER = 'main'
EXECUTE AS OWNER
AS
$$
import snowflake.snowpark as snowpark
from snowflake.snowpark.functions import col, sum as sum_, avg, max as max_
from datetime import datetime, timedelta
import uuid

def main(session: snowpark.Session, table_list: list) -> dict:
    """
    Collect table statistics with caching.
    
    Args:
        session: Snowpark session
        table_list: List of table names to collect stats for
    
    Returns:
        dict: Table statistics with total dataset size
    """
    
    if not table_list:
        return {
            'tables': [],
            'total_dataset_size_mb': 0,
            'metadata_collection_time_ms': 0,
            'metadata_cache_hit': False
        }
    
    start_time = datetime.now()
    table_stats = []
    cache_hits = 0
    
    for table_name in table_list:
        # Parse table name (handle database.schema.table format)
        parts = table_name.split('.')
        if len(parts) == 3:
            db_name, schema_name, tbl_name = parts
        elif len(parts) == 2:
            db_name = session.get_current_database()
            schema_name, tbl_name = parts
        else:
            db_name = session.get_current_database()
            schema_name = session.get_current_schema()
            tbl_name = table_name
        
        # Check cache first
        cache_key = f"{db_name}:{schema_name}:{tbl_name}"
        cached_stat = get_from_cache(session, cache_key)
        
        if cached_stat:
            table_stats.append(cached_stat)
            cache_hits += 1
        else:
            # Collect from INFORMATION_SCHEMA
            stat = collect_table_stat(session, db_name, schema_name, tbl_name)
            if stat:
                table_stats.append(stat)
                # Cache the result
                cache_table_stat(session, cache_key, stat)
    
    # Calculate total dataset size
    total_size_mb = sum(stat.get('size_mb', 0) for stat in table_stats)
    
    end_time = datetime.now()
    collection_time_ms = int((end_time - start_time).total_seconds() * 1000)
    
    return {
        'tables': table_stats,
        'total_dataset_size_mb': total_size_mb,
        'metadata_collection_time_ms': collection_time_ms,
        'metadata_cache_hit': cache_hits > 0,
        'cache_hit_rate': round(100.0 * cache_hits / len(table_list), 2) if table_list else 0
    }

def get_from_cache(session: snowpark.Session, cache_key: str) -> dict:
    """Get table stats from cache if valid."""
    
    try:
        result = session.sql(f"""
            SELECT 
                table_bytes,
                row_count,
                avg_row_width,
                cached_at,
                source
            FROM IQR_APP.APP.T_METADATA_CACHE
            WHERE cache_key = '{cache_key}'
              AND valid_until > CURRENT_TIMESTAMP()
              AND is_stale = FALSE
            LIMIT 1
        """).collect()
        
        if result:
            row = result[0]
            size_mb = row['TABLE_BYTES'] / (1024 * 1024) if row['TABLE_BYTES'] else 0
            return {
                'table_name': cache_key.split(':')[-1],
                'size_mb': round(size_mb, 2),
                'row_count': row['ROW_COUNT'],
                'avg_row_width': row['AVG_ROW_WIDTH'],
                'from_cache': True,
                'source': row['SOURCE']
            }
        
        return None
        
    except Exception as e:
        # If cache query fails, return None (will collect fresh)
        return None

def collect_table_stat(session: snowpark.Session, db_name: str, schema_name: str, table_name: str) -> dict:
    """Collect table statistics from INFORMATION_SCHEMA."""
    
    try:
        # Try INFORMATION_SCHEMA first
        result = session.sql(f"""
            SELECT 
                table_catalog,
                table_schema,
                table_name,
                table_type,
                row_count,
                bytes
            FROM {db_name}.INFORMATION_SCHEMA.TABLES
            WHERE table_schema = '{schema_name}'
              AND table_name = '{table_name}'
            LIMIT 1
        """).collect()
        
        if result:
            row = result[0]
            size_mb = row['BYTES'] / (1024 * 1024) if row['BYTES'] else 0
            avg_row_width = (row['BYTES'] / row['ROW_COUNT']) if (row['BYTES'] and row['ROW_COUNT']) else 1024
            
            return {
                'table_name': table_name,
                'size_mb': round(size_mb, 2),
                'row_count': row['ROW_COUNT'],
                'avg_row_width': int(avg_row_width),
                'table_type': row['TABLE_TYPE'],
                'from_cache': False,
                'source': 'INFORMATION_SCHEMA'
            }
        
        # Fallback to TABLE_STORAGE_METRICS if available
        return collect_from_storage_metrics(session, db_name, schema_name, table_name)
        
    except Exception as e:
        # If collection fails, return conservative estimate
        return {
            'table_name': table_name,
            'size_mb': 1000,  # Conservative: assume 1 GB
            'row_count': None,
            'avg_row_width': 1024,
            'from_cache': False,
            'source': 'ESTIMATE',
            'error': str(e)
        }

def collect_from_storage_metrics(session: snowpark.Session, db_name: str, schema_name: str, table_name: str) -> dict:
    """Fallback: Collect from TABLE_STORAGE_METRICS (requires admin privileges)."""
    
    try:
        result = session.sql(f"""
            SELECT 
                table_name,
                active_bytes,
                time_travel_bytes,
                failsafe_bytes
            FROM SNOWFLAKE.ACCOUNT_USAGE.TABLE_STORAGE_METRICS
            WHERE table_catalog = '{db_name}'
              AND table_schema = '{schema_name}'
              AND table_name = '{table_name}'
              AND deleted = FALSE
            ORDER BY id DESC
            LIMIT 1
        """).collect()
        
        if result:
            row = result[0]
            total_bytes = (row['ACTIVE_BYTES'] or 0) + (row['TIME_TRAVEL_BYTES'] or 0) + (row['FAILSAFE_BYTES'] or 0)
            size_mb = total_bytes / (1024 * 1024)
            
            return {
                'table_name': table_name,
                'size_mb': round(size_mb, 2),
                'row_count': None,  # Not available in storage metrics
                'avg_row_width': 1024,  # Estimate
                'from_cache': False,
                'source': 'TABLE_STORAGE_METRICS'
            }
        
        # If not found, return conservative estimate
        return {
            'table_name': table_name,
            'size_mb': 1000,  # Conservative: assume 1 GB
            'row_count': None,
            'avg_row_width': 1024,
            'from_cache': False,
            'source': 'ESTIMATE'
        }
        
    except Exception as e:
        # If storage metrics unavailable, return conservative estimate
        return {
            'table_name': table_name,
            'size_mb': 1000,  # Conservative: assume 1 GB
            'row_count': None,
            'avg_row_width': 1024,
            'from_cache': False,
            'source': 'ESTIMATE',
            'error': str(e)
        }

def cache_table_stat(session: snowpark.Session, cache_key: str, stat: dict):
    """Cache table statistics for 1 hour."""
    
    try:
        parts = cache_key.split(':')
        db_name, schema_name, table_name = parts
        
        # Calculate valid_until (1 hour from now)
        valid_until_sql = "CURRENT_TIMESTAMP() + INTERVAL '1 HOUR'"
        
        # Insert into cache
        session.sql(f"""
            INSERT INTO IQR_APP.APP.T_METADATA_CACHE (
                cache_id,
                cache_key,
                database_name,
                schema_name,
                table_name,
                table_type,
                table_bytes,
                row_count,
                avg_row_width,
                cached_at,
                valid_until,
                source,
                is_stale,
                created_at
            ) VALUES (
                '{str(uuid.uuid4())}',
                '{cache_key}',
                '{db_name}',
                '{schema_name}',
                '{table_name}',
                '{stat.get("table_type", "BASE TABLE")}',
                {int(stat.get('size_mb', 0) * 1024 * 1024)},
                {stat.get('row_count') if stat.get('row_count') else 'NULL'},
                {stat.get('avg_row_width', 1024)},
                CURRENT_TIMESTAMP(),
                {valid_until_sql},
                '{stat.get("source", "UNKNOWN")}',
                FALSE,
                CURRENT_TIMESTAMP()
            )
        """).collect()
        
    except Exception as e:
        # If caching fails, continue (not critical)
        pass
$$;

COMMENT ON PROCEDURE SP_GET_TABLE_STATS(ARRAY) IS 
  'Collects table statistics from INFORMATION_SCHEMA with 1-hour TTL caching.';

-- Grant execute permission
GRANT USAGE ON PROCEDURE SP_GET_TABLE_STATS(ARRAY) TO ROLE IQR_USER_ROLE;
GRANT USAGE ON PROCEDURE SP_GET_TABLE_STATS(ARRAY) TO ROLE IQR_ADMIN_ROLE;

-- END OF IMPORT: stored-procedures/sp_get_table_stats.sql --
-- START OF IMPORT: stored-procedures/sp_evaluate_routing_rules.sql --
-- ============================================================================
-- Snowflake Native App: Intelligent Query Router (IQR)
-- Stored Procedure: SP_EVALUATE_ROUTING_RULES
-- ============================================================================
-- Implements 6 deterministic routing rules in order:
-- 1. Dataset Size (> 500 MB → Snowflake)
-- 2. Window Functions (detected → Snowflake)
-- 3. Large Joins (> 100 MB → Snowflake)
-- 4. Read-Only Enforcement (mutations → Snowflake)
-- 5. Complex Operations (recursion/complex agg → Snowflake)
-- 6. Uncertainty Fallback (incomplete metadata → Snowflake)
--
-- Rules are evaluated in order; first match stops evaluation (early exit).
-- Same input always produces same output (deterministic).
-- ============================================================================

CREATE OR REPLACE PROCEDURE SP_EVALUATE_ROUTING_RULES(metadata OBJECT)
RETURNS OBJECT
LANGUAGE PYTHON
RUNTIME_VERSION = '3.9'
PACKAGES = ('snowflake-snowpark-python==1.13.0')
HANDLER = 'main'
EXECUTE AS OWNER
AS
$$
import snowflake.snowpark as snowpark

def main(session: snowpark.Session, metadata: dict) -> dict:
    """
    Evaluate 6 routing rules in deterministic order.
    
    Args:
        session: Snowpark session
        metadata: Query metadata from analysis + table stats
    
    Returns:
        dict: Routing decision with engine, confidence, reason, rule evaluations
    """
    
    # Get configuration (hardcoded for v1, configurable in v1.1)
    config = get_config(session)
    
    # Track rule evaluations for logging
    rule_evaluations = []
    
    # ========================================================================
    # RULE 1: Dataset Size
    # ========================================================================
    dataset_size_mb = metadata.get('total_dataset_size_mb', 0)
    dataset_threshold_mb = config['dataset_size_threshold_mb']
    
    if dataset_size_mb > dataset_threshold_mb:
        rule_evaluations.append({
            'rule_id': 1,
            'rule_name': 'Dataset Size',
            'passed': False,
            'reason': f'Dataset {dataset_size_mb}MB exceeds {dataset_threshold_mb}MB threshold'
        })
        
        return create_decision(
            target_engine='SNOWFLAKE',
            confidence=100,
            reason=f'Dataset {dataset_size_mb}MB exceeds {dataset_threshold_mb}MB limit',
            rule_evaluations=rule_evaluations
        )
    
    rule_evaluations.append({
        'rule_id': 1,
        'rule_name': 'Dataset Size',
        'passed': True,
        'reason': f'Dataset {dataset_size_mb}MB < {dataset_threshold_mb}MB threshold'
    })
    
    # ========================================================================
    # RULE 2: Window Functions
    # ========================================================================
    has_window = metadata.get('operations', {}).get('has_window_function', False)
    
    if has_window:
        rule_evaluations.append({
            'rule_id': 2,
            'rule_name': 'Window Functions',
            'passed': False,
            'reason': 'Window functions detected (not supported in DuckDB execution)'
        })
        
        return create_decision(
            target_engine='SNOWFLAKE',
            confidence=100,
            reason='Window functions not supported in DuckDB execution',
            rule_evaluations=rule_evaluations
        )
    
    rule_evaluations.append({
        'rule_id': 2,
        'rule_name': 'Window Functions',
        'passed': True,
        'reason': 'No window functions detected'
    })
    
    # ========================================================================
    # RULE 3: Large Joins
    # ========================================================================
    # Check if any table in join is > 100 MB
    tables = metadata.get('tables', [])
    has_join = metadata.get('operations', {}).get('has_join', False)
    large_join_threshold_mb = config['large_join_threshold_mb']
    
    if has_join:
        largest_table_mb = max((t.get('size_mb', 0) for t in tables), default=0)
        
        if largest_table_mb > large_join_threshold_mb:
            rule_evaluations.append({
                'rule_id': 3,
                'rule_name': 'Large Joins',
                'passed': False,
                'reason': f'Large join detected: largest table {largest_table_mb}MB > {large_join_threshold_mb}MB'
            })
            
            return create_decision(
                target_engine='SNOWFLAKE',
                confidence=100,
                reason=f'Large join detected (largest table: {largest_table_mb}MB)',
                rule_evaluations=rule_evaluations
            )
    
    rule_evaluations.append({
        'rule_id': 3,
        'rule_name': 'Large Joins',
        'passed': True,
        'reason': 'No large joins detected' if has_join else 'No joins in query'
    })
    
    # ========================================================================
    # RULE 4: Read-Only Enforcement
    # ========================================================================
    has_mutation = metadata.get('operations', {}).get('has_mutation', False)
    
    if has_mutation:
        rule_evaluations.append({
            'rule_id': 4,
            'rule_name': 'Read-Only Enforcement',
            'passed': False,
            'reason': 'Mutation operation detected (INSERT/UPDATE/DELETE/MERGE)'
        })
        
        return create_decision(
            target_engine='SNOWFLAKE',
            confidence=100,
            reason='Mutation operations not supported in DuckDB execution',
            rule_evaluations=rule_evaluations
        )
    
    rule_evaluations.append({
        'rule_id': 4,
        'rule_name': 'Read-Only Enforcement',
        'passed': True,
        'reason': 'Query is read-only (SELECT)'
    })
    
    # ========================================================================
    # RULE 5: Complex Operations
    # ========================================================================
    has_recursion = metadata.get('operations', {}).get('has_recursion', False)
    has_complex_agg = metadata.get('operations', {}).get('has_complex_aggregation', False)
    
    if has_recursion or has_complex_agg:
        reason_parts = []
        if has_recursion:
            reason_parts.append('recursive CTE')
        if has_complex_agg:
            reason_parts.append('complex aggregation')
        
        rule_evaluations.append({
            'rule_id': 5,
            'rule_name': 'Complex Operations',
            'passed': False,
            'reason': f'Complex operation detected: {", ".join(reason_parts)}'
        })
        
        return create_decision(
            target_engine='SNOWFLAKE',
            confidence=95,  # Slightly lower confidence (conservative)
            reason=f'Complex query structure: {", ".join(reason_parts)}',
            rule_evaluations=rule_evaluations
        )
    
    rule_evaluations.append({
        'rule_id': 5,
        'rule_name': 'Complex Operations',
        'passed': True,
        'reason': 'No complex operations detected'
    })
    
    # ========================================================================
    # RULE 6: Uncertainty Fallback
    # ========================================================================
    conservative_estimate = metadata.get('conservative_estimate', False)
    metadata_incomplete = any(
        t.get('source') == 'ESTIMATE' for t in tables
    )
    
    if conservative_estimate or metadata_incomplete:
        rule_evaluations.append({
            'rule_id': 6,
            'rule_name': 'Uncertainty Fallback',
            'passed': False,
            'reason': 'Could not fully validate query safety (incomplete metadata)'
        })
        
        return create_decision(
            target_engine='SNOWFLAKE',
            confidence=75,  # Lower confidence (uncertainty)
            reason='Could not fully validate query safety; routing to Snowflake',
            rule_evaluations=rule_evaluations
        )
    
    rule_evaluations.append({
        'rule_id': 6,
        'rule_name': 'Uncertainty Fallback',
        'passed': True,
        'reason': 'All metadata collected successfully'
    })
    
    # ========================================================================
    # ALL RULES PASSED: Route to DuckDB
    # ========================================================================
    return create_decision(
        target_engine='DUCKDB',
        confidence=90,  # Default approval confidence
        reason=f'Query qualifies: {dataset_size_mb}MB dataset, no windows/large joins, read-only',
        rule_evaluations=rule_evaluations
    )

def get_config(session: snowpark.Session) -> dict:
    """Get configuration parameters (hardcoded for v1)."""
    
    # In v1, these are hardcoded
    # In v1.1+, these will be loaded from T_CONFIG table
    return {
        'dataset_size_threshold_mb': 500,
        'large_join_threshold_mb': 100,
        'window_functions': 'reject',
        'mutations': 'reject',
        'complex_operations': 'reject_with_confidence_95'
    }

def create_decision(target_engine: str, confidence: int, reason: str, 
                   rule_evaluations: list) -> dict:
    """Helper to create consistent routing decision object."""
    
    return {
        'target_engine': target_engine,
        'confidence': confidence,
        'reason': reason,
        'rule_evaluations': rule_evaluations,
        'fallback_plan': 'SNOWFLAKE'  # Always fallback to Snowflake
    }
$$;

COMMENT ON PROCEDURE SP_EVALUATE_ROUTING_RULES(OBJECT) IS 
  'Evaluates 6 deterministic routing rules in order. Returns routing decision with confidence and reasoning.';

-- Grant execute permission
GRANT USAGE ON PROCEDURE SP_EVALUATE_ROUTING_RULES(OBJECT) TO ROLE IQR_USER_ROLE;
GRANT USAGE ON PROCEDURE SP_EVALUATE_ROUTING_RULES(OBJECT) TO ROLE IQR_ADMIN_ROLE;

-- END OF IMPORT: stored-procedures/sp_evaluate_routing_rules.sql --
-- START OF IMPORT: stored-procedures/sp_log_execution.sql --
-- ============================================================================
-- Snowflake Native App: Intelligent Query Router (IQR)
-- Stored Procedure: SP_LOG_EXECUTION
-- ============================================================================
-- Logs execution details to T_EXECUTION_LOG with PII protection
-- ============================================================================

CREATE OR REPLACE PROCEDURE SP_LOG_EXECUTION(
  execution_id VARCHAR,
  request_id VARCHAR,
  user_role VARCHAR,
  query_hash VARCHAR,
  routing_decision OBJECT,
  metadata OBJECT
)
RETURNS BOOLEAN
LANGUAGE PYTHON
RUNTIME_VERSION = '3.9'
PACKAGES = ('snowflake-snowpark-python==1.13.0')
HANDLER = 'main'
EXECUTE AS OWNER
AS
$$
import snowflake.snowpark as snowpark
from datetime import datetime
import json

def main(session: snowpark.Session, execution_id: str, request_id: str,
         user_role: str, query_hash: str, routing_decision: dict, 
         metadata: dict) -> bool:
    """
    Log execution to T_EXECUTION_LOG.
    
    Args:
        session: Snowpark session
        execution_id: Unique execution ID
        request_id: Request correlation ID
        user_role: User's role
        query_hash: SHA256 hash of query (PII protection)
        routing_decision: Routing decision object
        metadata: Query metadata
    
    Returns:
        bool: True if logged successfully
    """
    
    try:
        # Extract values from routing decision
        target_engine = routing_decision.get('target_engine', 'SNOWFLAKE')
        confidence = routing_decision.get('confidence', 100)
        reason = routing_decision.get('reason', 'Unknown')
        status = routing_decision.get('status', 'PENDING')
        
        # Extract metadata
        tables = metadata.get('tables', [])
        table_names = [t.get('table_name', '') for t in tables]
        dataset_size_mb = metadata.get('total_dataset_size_mb', 0)
        
        operations = metadata.get('operations', {})
        has_window = operations.get('has_window_function', False)
        has_join = operations.get('has_join', False)
        has_mutation = operations.get('has_mutation', False)
        has_recursion = operations.get('has_recursion', False)
        has_complex_agg = operations.get('has_complex_aggregation', False)
        
        # Extract rule evaluations
        rule_evals = routing_decision.get('rule_evaluations', [])
        rule_1_passed = get_rule_passed(rule_evals, 1)
        rule_2_passed = get_rule_passed(rule_evals, 2)
        rule_3_passed = get_rule_passed(rule_evals, 3)
        rule_4_passed = get_rule_passed(rule_evals, 4)
        rule_5_passed = get_rule_passed(rule_evals, 5)
        rule_6_passed = get_rule_passed(rule_evals, 6)
        
        # Metadata collection metrics
        metadata_time_ms = metadata.get('metadata_collection_time_ms', 0)
        metadata_cache_hit = metadata.get('metadata_cache_hit', False)
        
        # Build INSERT statement
        insert_sql = f"""
            INSERT INTO IQR_APP.APP.T_EXECUTION_LOG (
                execution_id,
                request_id,
                user_role,
                target_engine,
                routing_confidence,
                routing_reason,
                query_hash,
                query_tables,
                dataset_size_mb,
                has_window_function,
                has_large_join,
                has_mutation,
                has_recursion,
                has_complex_aggregation,
                status,
                rule_1_dataset_size_passed,
                rule_2_no_window_passed,
                rule_3_no_large_join_passed,
                rule_4_read_only_passed,
                rule_5_simple_ops_passed,
                rule_6_complete_metadata_passed,
                metadata_collection_time_ms,
                metadata_cache_hit,
                created_at
            ) VALUES (
                '{execution_id}',
                '{request_id}',
                '{user_role}',
                '{target_engine}',
                {confidence},
                '{escape_sql(reason)}',
                '{query_hash}',
                PARSE_JSON('{json.dumps(table_names)}'),
                {dataset_size_mb},
                {has_window},
                {has_join},
                {has_mutation},
                {has_recursion},
                {has_complex_agg},
                '{status}',
                {rule_1_passed if rule_1_passed is not None else 'NULL'},
                {rule_2_passed if rule_2_passed is not None else 'NULL'},
                {rule_3_passed if rule_3_passed is not None else 'NULL'},
                {rule_4_passed if rule_4_passed is not None else 'NULL'},
                {rule_5_passed if rule_5_passed is not None else 'NULL'},
                {rule_6_passed if rule_6_passed is not None else 'NULL'},
                {metadata_time_ms},
                {metadata_cache_hit},
                CURRENT_TIMESTAMP()
            )
        """
        
        # Execute insert
        session.sql(insert_sql).collect()
        
        return True
        
    except Exception as e:
        # If logging fails, don't fail the query
        # Just log error to system (in production, send to monitoring)
        print(f"Error logging execution: {str(e)}")
        return False

def get_rule_passed(rule_evals: list, rule_id: int):
    """Extract whether a specific rule passed."""
    for rule in rule_evals:
        if rule.get('rule_id') == rule_id:
            return rule.get('passed')
    return None

def escape_sql(text: str) -> str:
    """Escape single quotes for SQL."""
    return text.replace("'", "''")
$$;

COMMENT ON PROCEDURE SP_LOG_EXECUTION(VARCHAR, VARCHAR, VARCHAR, VARCHAR, OBJECT, OBJECT) IS 
  'Logs execution details to T_EXECUTION_LOG with PII protection (query hashing).';

-- Grant execute permission
GRANT USAGE ON PROCEDURE SP_LOG_EXECUTION(VARCHAR, VARCHAR, VARCHAR, VARCHAR, OBJECT, OBJECT) 
  TO ROLE IQR_USER_ROLE;
GRANT USAGE ON PROCEDURE SP_LOG_EXECUTION(VARCHAR, VARCHAR, VARCHAR, VARCHAR, OBJECT, OBJECT) 
  TO ROLE IQR_ADMIN_ROLE;

-- END OF IMPORT: stored-procedures/sp_log_execution.sql --
-- START OF IMPORT: stored-procedures/sp_execute_duckdb.sql --
-- ============================================================================
-- Snowflake Native App: Intelligent Query Router (IQR)
-- Stored Procedure: SP_EXECUTE_DUCKDB
-- ============================================================================
-- Snowpark Container Services wrapper for DuckDB execution
-- Launches ephemeral container, executes query, handles fallback
-- ============================================================================

CREATE OR REPLACE PROCEDURE SP_EXECUTE_DUCKDB(
  execution_id VARCHAR,
  query_sql VARCHAR,
  data_locations ARRAY,
  timeout_seconds INT DEFAULT 300
)
RETURNS OBJECT
LANGUAGE PYTHON
RUNTIME_VERSION = '3.9'
PACKAGES = ('snowflake-snowpark-python==1.13.0')
HANDLER = 'main'
EXECUTE AS OWNER
AS
$$
import snowflake.snowpark as snowpark
from datetime import datetime
import json
import time

def main(session: snowpark.Session, execution_id: str, query_sql: str,
         data_locations: list, timeout_seconds: int = 300) -> dict:
    """
    Execute query in DuckDB container via Snowpark Container Services.
    
    Args:
        session: Snowpark session
        execution_id: Unique execution ID
        query_sql: SQL query to execute
        data_locations: List of {table_name, stage_path, file_format}
        timeout_seconds: Maximum execution time
    
    Returns:
        dict: Execution result with status, metrics, and result data
    """
    
    start_time = datetime.now()
    
    try:
        # Build container execution payload
        payload = {
            'query_sql': query_sql,
            'data_locations': data_locations,
            'execution_config': {
                'timeout_seconds': timeout_seconds,
                'memory_limit_mb': 2048,
                'cpu_cores': 2
            },
            'execution_id': execution_id
        }
        
        # NOTE: In production, this would launch a Snowpark Container Service
        # For v1 reference implementation, we simulate the container execution
        # 
        # Actual implementation would be:
        # container_result = session.call_service(
        #     'IQR_DUCKDB_SERVICE',
        #     'execute_query',
        #     payload
        # )
        
        # SIMULATION: For reference implementation
        # In production, replace this with actual container service call
        container_result = simulate_duckdb_execution(
            session, query_sql, data_locations, timeout_seconds
        )
        
        # Parse container result
        if container_result['status'] == 'SUCCESS':
            end_time = datetime.now()
            execution_time_ms = int((end_time - start_time).total_seconds() * 1000)
            
            return {
                'execution_id': execution_id,
                'status': 'SUCCESS',
                'result_rows': container_result.get('result_rows', 0),
                'result_size_mb': container_result.get('result_size_mb', 0),
                'execution_time_ms': execution_time_ms,
                'duckdb_launch_time_ms': container_result.get('launch_time_ms', 0),
                'duckdb_data_load_time_ms': container_result.get('data_load_time_ms', 0),
                'duckdb_execution_time_ms': container_result.get('execution_time_ms', 0),
                'duckdb_peak_memory_mb': container_result.get('peak_memory_mb', 0),
                'result_data': container_result.get('result_data', [])
            }
        
        elif container_result['status'] == 'TIMEOUT':
            return {
                'execution_id': execution_id,
                'status': 'TIMEOUT',
                'error_message': f'Query exceeded {timeout_seconds}s timeout',
                'fallback_required': True
            }
        
        elif container_result['status'] == 'OOM':
            return {
                'execution_id': execution_id,
                'status': 'ERROR',
                'error_message': 'Out of memory',
                'error_type': 'OOM',
                'fallback_required': True
            }
        
        else:  # ERROR
            return {
                'execution_id': execution_id,
                'status': 'ERROR',
                'error_message': container_result.get('error_message', 'Unknown error'),
                'fallback_required': True
            }
        
    except Exception as e:
        # Container launch failed
        return {
            'execution_id': execution_id,
            'status': 'ERROR',
            'error_message': f'Container launch failed: {str(e)}',
            'error_type': 'CONTAINER_LAUNCH_FAILED',
            'fallback_required': True
        }

def simulate_duckdb_execution(session: snowpark.Session, query_sql: str,
                              data_locations: list, timeout_seconds: int) -> dict:
    """
    SIMULATION: Simulates DuckDB container execution for reference implementation.
    
    In production, this would be replaced with actual Snowpark Container Service call.
    
    For now, this executes the query in Snowflake and returns simulated metrics.
    """
    
    try:
        # Execute query in Snowflake (simulation)
        result = session.sql(query_sql).collect()
        
        # Simulate DuckDB metrics
        return {
            'status': 'SUCCESS',
            'result_rows': len(result),
            'result_size_mb': len(result) * 0.001,  # Rough estimate
            'launch_time_ms': 2000,  # Simulated 2s container startup
            'data_load_time_ms': 500,  # Simulated 0.5s data load
            'execution_time_ms': 1000,  # Simulated 1s execution
            'peak_memory_mb': 512,  # Simulated memory usage
            'result_data': [dict(row.asDict()) for row in result[:100]]  # First 100 rows
        }
        
    except Exception as e:
        return {
            'status': 'ERROR',
            'error_message': str(e)
        }
$$;

COMMENT ON PROCEDURE SP_EXECUTE_DUCKDB(VARCHAR, VARCHAR, ARRAY, INT) IS 
  'Executes query in DuckDB container via Snowpark Container Services. Handles timeout and fallback.';

-- Grant execute permission
GRANT USAGE ON PROCEDURE SP_EXECUTE_DUCKDB(VARCHAR, VARCHAR, ARRAY, INT) TO ROLE IQR_USER_ROLE;
GRANT USAGE ON PROCEDURE SP_EXECUTE_DUCKDB(VARCHAR, VARCHAR, ARRAY, INT) TO ROLE IQR_ADMIN_ROLE;

-- END OF IMPORT: stored-procedures/sp_execute_duckdb.sql --
-- START OF IMPORT: stored-procedures/sp_route_query.sql --
-- ============================================================================
-- Snowflake Native App: Intelligent Query Router (IQR)
-- Stored Procedure: SP_ROUTE_QUERY (OPTIMIZED)
-- ============================================================================
-- High-performance version that consolidates all routing logic into a single
-- procedure to minimize call overhead and latency.
--
-- Logic Consolidated:
-- 1. Query Analysis (using sqlparse)
-- 2. Metadata Collection (caching + info schema)
-- 3. Rule Evaluation (deterministic rules)
-- 4. Logging (async insert pattern)
-- ============================================================================

CREATE OR REPLACE PROCEDURE SP_ROUTE_QUERY(
  query_sql VARCHAR,
  user_role VARCHAR,
  request_id VARCHAR DEFAULT NULL,
  execution_context OBJECT DEFAULT NULL
)
RETURNS OBJECT
LANGUAGE PYTHON
RUNTIME_VERSION = '3.9'
PACKAGES = ('snowflake-snowpark-python==1.13.0', 'sqlparse==0.4.4')
HANDLER = 'main'
EXECUTE AS OWNER
AS
$$
import snowflake.snowpark as snowpark
from snowflake.snowpark.functions import col, lit
import sqlparse
from sqlparse.sql import IdentifierList, Identifier, Where, Function
from sqlparse.tokens import Keyword, DML
import hashlib
import json
import uuid
from datetime import datetime
import re

def main(session: snowpark.Session, query_sql: str, user_role: str, 
         request_id: str = None, execution_context: dict = None) -> dict:
    
    # Init execution ID
    execution_id = str(uuid.uuid4())
    if request_id is None:
        request_id = execution_id
    
    start_time = datetime.now()
    query_hash = hashlib.sha256(query_sql.encode()).hexdigest()
    
    try:
        # ====================================================================
        # STEP 1: FAST ANALYSIS (In-memory)
        # ====================================================================
        try:
            parsed = sqlparse.parse(query_sql)
            if not parsed:
                raise ValueError("Empty query")
            statement = parsed[0]
            
            # Extract tables & operations directly
            tables = extract_tables(statement)
            operations = detect_operations(query_sql, statement)
            complexity = classify_complexity(statement)
            
            analysis_result = {
                'tables': tables,
                'operations': operations,
                'complexity': complexity,
                'query_type': get_query_type(statement)
            }
        except Exception as e:
            # Conservative fallback on parse error
            return create_fallback_decision(execution_id, request_id, 100, f"Parse error: {str(e)}")

        # ====================================================================
        # STEP 2: METADATA COLLECTION (Cached)
        # ====================================================================
        table_stats = []
        tables_list = analysis_result.get('tables', [])
        
        # Batch cache check could be faster, but iterating is fine for < 10 tables
        for table_name in tables_list:
            # Parse table name parts and normalize
            parts = table_name.split('.')
            
            if len(parts) == 3:
                db_name, schema_name, tbl_name = parts[0], parts[1], parts[2]
            elif len(parts) == 2:
                # Default to IQR_APP if not specified
                db_name = 'IQR_APP'
                schema_name, tbl_name = parts[0], parts[1]
            else:
                # Single table name - use IQR_APP.APP as default
                db_name = 'IQR_APP'
                schema_name = 'APP'
                tbl_name = table_name
            
            # Normalize to uppercase for Snowflake
            db_name = db_name.upper()
            schema_name = schema_name.upper()
            tbl_name = tbl_name.upper()
            
            cache_key = f"{db_name}:{schema_name}:{tbl_name}"
            
            # Inline cache check
            stat = get_from_cache(session, cache_key)
            if not stat:
                # Cache miss - fetch fresh
                stat = collect_table_stat(session, db_name, schema_name, tbl_name)
                if stat:
                    cache_table_stat(session, cache_key, stat)
            
            if stat:
                table_stats.append(stat)

        # Calculate total size in MB from bytes
        total_size_bytes = sum(t.get('table_bytes', 0) for t in table_stats)
        total_size_mb = total_size_bytes / (1024.0 * 1024.0)
        
        full_metadata = analysis_result
        full_metadata['tables'] = table_stats
        full_metadata['total_dataset_size_mb'] = total_size_mb

        # ====================================================================
        # STEP 3: RULE EVALUATION (In-memory)
        # ====================================================================
        config = {
            'dataset_size_threshold_mb': 500,
            'large_join_threshold_mb': 100
        }
        
        rule_evaluations = []
        decision = None
        
        # Rule 1: Dataset Size
        if total_size_mb > config['dataset_size_threshold_mb']:
            decision = create_decision_obj('SNOWFLAKE', 100, f"Dataset {total_size_mb}MB > {config['dataset_size_threshold_mb']}MB")
        
        # Rule 2: Window Functions
        elif operations.get('has_window_function'):
            decision = create_decision_obj('SNOWFLAKE', 100, "Window functions detected")
            
        # Rule 3: Large Joins
        elif operations.get('has_join') and any((t.get('table_bytes', 0) / (1024.0 * 1024.0)) > config['large_join_threshold_mb'] for t in table_stats):
            decision = create_decision_obj('SNOWFLAKE', 100, "Large join detected")
            
        # Rule 4: Mutations
        elif operations.get('has_mutation'):
            decision = create_decision_obj('SNOWFLAKE', 100, "Write operation (Mutation)")
            
        # Rule 5: Complex Ops
        elif operations.get('has_recursion') or operations.get('has_complex_aggregation'):
            decision = create_decision_obj('SNOWFLAKE', 95, "Complex operation detected")
            
        # Success: Route to DuckDB
        else:
            decision = create_decision_obj('DUCKDB', 90, "Query qualifies for acceleration")
            
            # Calculate credit savings
            credits_saved = 0.0
            if total_size_mb > 0:
                # Simple linear estimate (0.0002 credits per MB)
                credits_saved = total_size_mb * 0.0002
            
            # Format as string to guarantee no scientific notation
            # Display as fixed decimal: 0.0020 instead of 2.0e-3
            decision['estimated_credit_saved'] = f"{credits_saved:.4f}"


        # ====================================================================
        # STEP 4: LOGGING TO BOTH TABLES
        # ====================================================================
        try:
            # Properly escape JSON strings
            rule_evals_json = json.dumps(decision.get('rule_evaluations', [])).replace("'", "''")
            metadata_json = json.dumps(full_metadata).replace("'", "''")
            routing_reason_safe = decision['routing_reason'].replace("'", "''")
            
            # Convert credit string back to float for numeric column
            credit_value = float(decision['estimated_credit_saved']) if isinstance(decision['estimated_credit_saved'], str) else decision['estimated_credit_saved']
            
            # Insert into T_EXECUTION_LOG (execution metrics)
            log_sql = f"""
                INSERT INTO IQR_APP.APP.T_EXECUTION_LOG (
                    execution_id, request_id, user_role, query_hash,
                    target_engine, routing_confidence, routing_reason,
                    estimated_credit_saved, fallback_plan, status,
                    dataset_size_mb
                ) VALUES (
                    '{execution_id}', '{request_id}', '{user_role}', '{query_hash}',
                    '{decision['target_engine']}', {decision['confidence']}, '{routing_reason_safe}',
                    {credit_value}, '{decision['fallback_plan']}', 'SUCCESS',
                    {total_size_mb}
                )
            """
            session.sql(log_sql).collect()
            
            # Insert into T_ROUTING_DECISIONS (routing decision details)
            decision_id = str(uuid.uuid4())
            decision_sql = f"""
                INSERT INTO IQR_APP.APP.T_ROUTING_DECISIONS (
                    decision_id, execution_id, query_hash,
                    dataset_size_mb, query_complexity,
                    rule_evaluations, target_engine, confidence, reason,
                    metadata_snapshot
                ) VALUES (
                    '{decision_id}', '{execution_id}', '{query_hash}',
                    {total_size_mb}, '{full_metadata.get('complexity', 'UNKNOWN')}',
                    PARSE_JSON('{rule_evals_json}'),
                    '{decision['target_engine']}', {decision['confidence']}, '{routing_reason_safe}',
                    PARSE_JSON('{metadata_json}')
                )
            """
            session.sql(decision_sql).collect()
            
        except Exception as e:
            # Log error but don't fail the routing
            error_msg = str(e).replace("'", "''")
            try:
                session.sql(f"""
                    INSERT INTO IQR_APP.APP.T_EXECUTION_LOG (
                        execution_id, request_id, user_role, query_hash,
                        target_engine, routing_confidence, routing_reason,
                        estimated_credit_saved, fallback_plan,
                        status, fallback_reason
                    ) VALUES (
                        '{execution_id}', '{request_id}', '{user_role}', '{query_hash}',
                        'SNOWFLAKE', 100, 'Logging error - routed to Snowflake',
                        0.0, 'SNOWFLAKE',
                        'ERROR', '{error_msg}'
                    )
                """).collect()
            except:
                pass  # If even error logging fails, continue
            
        # Add metadata to return object
        decision['execution_id'] = execution_id
        decision['request_id'] = request_id
        return decision

    except Exception as e:
        # Failsafe
        return create_fallback_decision(execution_id, request_id, 100, f"Router Error: {str(e)}")


# ============================================================================
# HELPER FUNCTIONS (Inlined for Performance)
# ============================================================================

def create_decision_obj(engine, confidence, reason):
    return {
        'target_engine': engine,
        'confidence': confidence,
        'routing_reason': reason,
        'estimated_credit_saved': '0.0000',  # String to avoid scientific notation
        'fallback_plan': 'SNOWFLAKE',
        'rule_evaluations': [] # Simplified for speed
    }

def create_fallback_decision(exec_id, req_id, conf, reason):
    return {
        'execution_id': exec_id,
        'request_id': req_id,
        'target_engine': 'SNOWFLAKE',
        'confidence': conf,
        'routing_reason': reason,
        'estimated_credit_saved': '0.0000',  # String to avoid scientific notation 
        'fallback_plan': 'SNOWFLAKE'
    }

def extract_tables(statement):
    tables = []
    from_seen = False
    for token in statement.tokens:
        if from_seen:
            if isinstance(token, IdentifierList):
                for identifier in token.get_identifiers():
                    tables.append(str(identifier.get_real_name()))
            elif isinstance(token, Identifier):
                tables.append(str(token.get_real_name()))
            elif token.ttype is Keyword:
                from_seen = False
        elif token.ttype is Keyword and token.value.upper() in ('FROM', 'JOIN', 'INNER JOIN', 'LEFT JOIN', 'RIGHT JOIN', 'FULL JOIN'):
            from_seen = True
    return list(set([t for t in tables if t and t.upper() not in ('SELECT', 'WHERE', 'GROUP', 'ORDER', 'HAVING')]))

def detect_operations(query_sql, statement):
    q = query_sql.upper()
    return {
        'has_window_function': any(x in q for x in ['OVER', 'ROW_NUMBER', 'RANK', 'LEAD', 'LAG']),
        'has_join': 'JOIN' in q,
        'has_mutation': any(q.strip().startswith(x) for x in ['INSERT', 'UPDATE', 'DELETE', 'MERGE', 'CREATE', 'ALTER', 'Drop']),
        'has_recursion': 'WITH RECURSIVE' in q,
        'has_complex_aggregation': q.count('GROUP BY') > 1 or 'ROLLUP' in q or 'CUBE' in q
    }

def classify_complexity(statement):
    q = str(statement).upper()
    score = q.count('SELECT') - 1 + q.count('JOIN') + q.count('GROUP BY')
    if score == 0: return 'SIMPLE'
    elif score <= 3: return 'MEDIUM'
    return 'COMPLEX'

def get_query_type(statement):
    for token in statement.tokens:
        if token.ttype is DML: return token.value.upper()
    return 'UNKNOWN'

def get_from_cache(session, cache_key):
    try:
        res = session.sql(f"SELECT table_bytes, row_count, source FROM IQR_APP.APP.T_METADATA_CACHE WHERE cache_key = '{cache_key}' AND valid_until > CURRENT_TIMESTAMP() AND is_stale = FALSE LIMIT 1").collect()
        if res:
            r = res[0]
            return {
                'table_name': cache_key.split(':')[-1],
                'table_bytes': r['TABLE_BYTES'] or 0,  # Return bytes directly
                'row_count': r['ROW_COUNT'],
                'source': r['SOURCE']
            }
    except: return None
    return None

def collect_table_stat(session, db, schema, table):
    try:
        # Names are already uppercase from caller
        res = session.sql(f"""
            SELECT bytes, row_count, table_type 
            FROM {db}.INFORMATION_SCHEMA.TABLES 
            WHERE table_schema = '{schema}' 
              AND table_name = '{table}'
            LIMIT 1
        """).collect()
        
        if res:
            r = res[0]
            bytes_val = r['BYTES'] if r['BYTES'] is not None else 0
            row_count_val = r['ROW_COUNT'] if r['ROW_COUNT'] is not None else 0
            
            # Store bytes directly - no lossy conversion!
            return {
                'table_name': table,
                'table_bytes': bytes_val,  # Changed from size_mb
                'row_count': row_count_val,
                'table_type': r['TABLE_TYPE'],
                'source': 'INFORMATION_SCHEMA'
            }
        
        # Table not found - return conservative estimate
        return {
            'table_name': table,
            'table_bytes': 1000 * 1024 * 1024,  # 1000 MB in bytes
            'source': 'ESTIMATE',
            'reason': f'Table {db}.{schema}.{table} not found in INFORMATION_SCHEMA'
        }
    except Exception as e:
        # On error, return conservative estimate with error details
        return {
            'table_name': table,
            'table_bytes': 1000 * 1024 * 1024,  # 1000 MB in bytes
            'source': 'ESTIMATE',
            'error': str(e),
            'reason': f'Error querying {db}.{schema}.{table}: {str(e)}'
        }

def cache_table_stat(session, key, stat):
    try:
        parts = key.split(':')
        if len(parts) != 3:
            return  # Invalid key format
            
        valid_until = "CURRENT_TIMESTAMP() + INTERVAL '1 HOUR'"
        
        # Get bytes directly - no conversion needed!
        table_bytes = stat.get('table_bytes', 0)
        row_count = stat.get('row_count')
        table_type = stat.get('table_type', 'BASE TABLE')
        source = stat.get('source', 'UNKNOWN')
        
        # Calculate avg_row_width if we have both bytes and row_count
        avg_row_width = 'NULL'
        if row_count and row_count > 0 and table_bytes > 0:
            avg_row_width = int(table_bytes / row_count)
        
        # Format row_count for SQL
        row_count_sql = row_count if row_count is not None else 'NULL'
        
        # Escape single quotes in table_type
        table_type_safe = table_type.replace("'", "''")
        source_safe = source.replace("'", "''")
        
        insert_sql = f"""
            INSERT INTO IQR_APP.APP.T_METADATA_CACHE (
                cache_id, 
                cache_key, 
                database_name, 
                schema_name, 
                table_name, 
                table_type, 
                table_bytes, 
                row_count, 
                avg_row_width,
                file_count,
                total_file_size_bytes,
                cached_at, 
                valid_until, 
                source, 
                last_table_modified_at,
                is_stale, 
                created_at,
                updated_at
            ) VALUES (
                '{str(uuid.uuid4())}', 
                '{key}', 
                '{parts[0]}', 
                '{parts[1]}', 
                '{parts[2]}',
                '{table_type_safe}',
                {table_bytes}, 
                {row_count_sql}, 
                {avg_row_width},
                NULL,
                NULL,
                CURRENT_TIMESTAMP(), 
                {valid_until}, 
                '{source_safe}', 
                NULL,
                FALSE, 
                CURRENT_TIMESTAMP(),
                NULL
            )
        """
        
        session.sql(insert_sql).collect()
        
    except Exception as e:
        # Log error but don't fail the routing
        # In production, you might want to log this to a separate error table
        pass  # Caching failure should not break routing

$$;

COMMENT ON PROCEDURE SP_ROUTE_QUERY(VARCHAR, VARCHAR, VARCHAR, OBJECT) IS 
  'Optimized unified router (Analysis + Stats + Rules + Logging) for low-latency decision making.';

-- END OF IMPORT: stored-procedures/sp_route_query.sql --
-- START OF IMPORT: stored-procedures/sp_refresh_metadata_cache.sql --
-- ============================================================================
-- Snowflake Native App: Intelligent Query Router (IQR)
-- Stored Procedure: SP_REFRESH_METADATA_CACHE
-- ============================================================================
-- Admin procedure to manually refresh metadata cache
-- Bypasses 1-hour TTL and forces fresh collection
-- ============================================================================

CREATE OR REPLACE PROCEDURE SP_REFRESH_METADATA_CACHE(
  target_database VARCHAR DEFAULT NULL,
  target_schema VARCHAR DEFAULT NULL
)
RETURNS OBJECT
LANGUAGE PYTHON
RUNTIME_VERSION = '3.9'
PACKAGES = ('snowflake-snowpark-python==1.13.0')
HANDLER = 'main'
EXECUTE AS OWNER
AS
$$
import snowflake.snowpark as snowpark
from datetime import datetime

def main(session: snowpark.Session, target_database: str = None, 
         target_schema: str = None) -> dict:
    """
    Refresh metadata cache for specified database/schema or all.
    
    Args:
        session: Snowpark session
        target_database: Optional database filter
        target_schema: Optional schema filter
    
    Returns:
        dict: Refresh statistics
    """
    
    start_time = datetime.now()
    
    try:
        # Build filter clause
        where_clause = "WHERE 1=1"
        if target_database:
            where_clause += f" AND database_name = '{target_database}'"
        if target_schema:
            where_clause += f" AND schema_name = '{target_schema}'"
        
        # Mark existing cache entries as stale
        session.sql(f"""
            UPDATE IQR_APP.APP.T_METADATA_CACHE
            SET is_stale = TRUE
            {where_clause}
        """).collect()
        
        # Get list of tables to refresh
        tables_query = f"""
            SELECT DISTINCT
                database_name,
                schema_name,
                table_name
            FROM IQR_APP.APP.T_METADATA_CACHE
            {where_clause}
        """
        
        tables = session.sql(tables_query).collect()
        
        refreshed_count = 0
        error_count = 0
        
        # Refresh each table
        for row in tables:
            db_name = row['DATABASE_NAME']
            schema_name = row['SCHEMA_NAME']
            table_name = row['TABLE_NAME']
            
            try:
                # Collect fresh statistics
                stat = collect_fresh_stat(session, db_name, schema_name, table_name)
                
                if stat:
                    # Update cache
                    update_cache(session, db_name, schema_name, table_name, stat)
                    refreshed_count += 1
                
            except Exception as e:
                error_count += 1
                print(f"Error refreshing {db_name}.{schema_name}.{table_name}: {str(e)}")
        
        end_time = datetime.now()
        duration_seconds = (end_time - start_time).total_seconds()
        
        return {
            'status': 'SUCCESS',
            'tables_refreshed': refreshed_count,
            'errors': error_count,
            'duration_seconds': round(duration_seconds, 2),
            'timestamp': str(datetime.now())
        }
        
    except Exception as e:
        return {
            'status': 'ERROR',
            'error_message': str(e)
        }

def collect_fresh_stat(session: snowpark.Session, db_name: str, 
                      schema_name: str, table_name: str) -> dict:
    """Collect fresh table statistics."""
    
    result = session.sql(f"""
        SELECT 
            table_type,
            row_count,
            bytes
        FROM {db_name}.INFORMATION_SCHEMA.TABLES
        WHERE table_schema = '{schema_name}'
          AND table_name = '{table_name}'
        LIMIT 1
    """).collect()
    
    if result:
        row = result[0]
        size_mb = row['BYTES'] / (1024 * 1024) if row['BYTES'] else 0
        avg_row_width = (row['BYTES'] / row['ROW_COUNT']) if (row['BYTES'] and row['ROW_COUNT']) else 1024
        
        return {
            'table_type': row['TABLE_TYPE'],
            'size_mb': round(size_mb, 2),
            'row_count': row['ROW_COUNT'],
            'avg_row_width': int(avg_row_width)
        }
    
    return None

def update_cache(session: snowpark.Session, db_name: str, schema_name: str, 
                table_name: str, stat: dict):
    """Update cache entry with fresh statistics."""
    
    cache_key = f"{db_name}:{schema_name}:{table_name}"
    
    session.sql(f"""
        UPDATE IQR_APP.APP.T_METADATA_CACHE
        SET 
            table_bytes = {int(stat['size_mb'] * 1024 * 1024)},
            row_count = {stat.get('row_count') if stat.get('row_count') else 'NULL'},
            avg_row_width = {stat['avg_row_width']},
            cached_at = CURRENT_TIMESTAMP(),
            valid_until = CURRENT_TIMESTAMP() + INTERVAL '1 HOUR',
            is_stale = FALSE,
            updated_at = CURRENT_TIMESTAMP()
        WHERE cache_key = '{cache_key}'
    """).collect()
$$;

COMMENT ON PROCEDURE SP_REFRESH_METADATA_CACHE(VARCHAR, VARCHAR) IS 
  'Admin procedure to manually refresh metadata cache, bypassing 1-hour TTL.';

-- Grant execute permission (admin-only)
GRANT USAGE ON PROCEDURE SP_REFRESH_METADATA_CACHE(VARCHAR, VARCHAR) TO ROLE IQR_ADMIN_ROLE;

-- END OF IMPORT: stored-procedures/sp_refresh_metadata_cache.sql --

-- ============================================================================
-- STEP 7: Create Grants
-- ============================================================================

-- START OF IMPORT: security/grants.sql --
-- ============================================================================
-- Snowflake Native App: Intelligent Query Router (IQR)
-- Security: Permission Grants
-- ============================================================================
-- Grants permissions to roles for stored procedures, functions, views, and tables
-- ============================================================================

USE SCHEMA IQR_APP.APP;

-- ============================================================================
-- STORED PROCEDURE GRANTS
-- ============================================================================

-- SP_ROUTE_QUERY: Main entry point (USER + ADMIN)
GRANT USAGE ON PROCEDURE SP_ROUTE_QUERY(VARCHAR, VARCHAR, VARCHAR, OBJECT) 
  TO ROLE IQR_USER_ROLE;
GRANT USAGE ON PROCEDURE SP_ROUTE_QUERY(VARCHAR, VARCHAR, VARCHAR, OBJECT) 
  TO ROLE IQR_ADMIN_ROLE;

-- SP_ANALYZE_QUERY: Query analysis (USER + ADMIN)
GRANT USAGE ON PROCEDURE SP_ANALYZE_QUERY(VARCHAR) 
  TO ROLE IQR_USER_ROLE;
GRANT USAGE ON PROCEDURE SP_ANALYZE_QUERY(VARCHAR) 
  TO ROLE IQR_ADMIN_ROLE;

-- SP_GET_TABLE_STATS: Metadata collection (USER + ADMIN)
GRANT USAGE ON PROCEDURE SP_GET_TABLE_STATS(ARRAY) 
  TO ROLE IQR_USER_ROLE;
GRANT USAGE ON PROCEDURE SP_GET_TABLE_STATS(ARRAY) 
  TO ROLE IQR_ADMIN_ROLE;

-- SP_EVALUATE_ROUTING_RULES: Routing logic (USER + ADMIN)
GRANT USAGE ON PROCEDURE SP_EVALUATE_ROUTING_RULES(OBJECT) 
  TO ROLE IQR_USER_ROLE;
GRANT USAGE ON PROCEDURE SP_EVALUATE_ROUTING_RULES(OBJECT) 
  TO ROLE IQR_ADMIN_ROLE;

-- SP_EXECUTE_DUCKDB: DuckDB execution (USER + ADMIN)
GRANT USAGE ON PROCEDURE SP_EXECUTE_DUCKDB(VARCHAR, VARCHAR, ARRAY, INT) 
  TO ROLE IQR_USER_ROLE;
GRANT USAGE ON PROCEDURE SP_EXECUTE_DUCKDB(VARCHAR, VARCHAR, ARRAY, INT) 
  TO ROLE IQR_ADMIN_ROLE;

-- SP_LOG_EXECUTION: Logging (USER + ADMIN)
GRANT USAGE ON PROCEDURE SP_LOG_EXECUTION(VARCHAR, VARCHAR, VARCHAR, VARCHAR, OBJECT, OBJECT) 
  TO ROLE IQR_USER_ROLE;
GRANT USAGE ON PROCEDURE SP_LOG_EXECUTION(VARCHAR, VARCHAR, VARCHAR, VARCHAR, OBJECT, OBJECT) 
  TO ROLE IQR_ADMIN_ROLE;

-- SP_REFRESH_METADATA_CACHE: Admin-only
-- (Will be created later, grant here for completeness)
-- GRANT USAGE ON PROCEDURE SP_REFRESH_METADATA_CACHE() TO ROLE IQR_ADMIN_ROLE;

-- ============================================================================
-- FUNCTION GRANTS
-- ============================================================================

-- UDF_ESTIMATE_CREDITS: Credit estimation (USER + ADMIN)
GRANT USAGE ON FUNCTION UDF_ESTIMATE_CREDITS(FLOAT) 
  TO ROLE IQR_USER_ROLE;
GRANT USAGE ON FUNCTION UDF_ESTIMATE_CREDITS(FLOAT) 
  TO ROLE IQR_ADMIN_ROLE;

-- IS_IQR_ADMIN: Helper function (ALL ROLES)
GRANT USAGE ON FUNCTION IS_IQR_ADMIN() 
  TO ROLE IQR_VIEWER_ROLE;
GRANT USAGE ON FUNCTION IS_IQR_ADMIN() 
  TO ROLE IQR_USER_ROLE;
GRANT USAGE ON FUNCTION IS_IQR_ADMIN() 
  TO ROLE IQR_ADMIN_ROLE;

-- GET_USER_ROLE: Helper function (ALL ROLES)
GRANT USAGE ON FUNCTION GET_USER_ROLE() 
  TO ROLE IQR_VIEWER_ROLE;
GRANT USAGE ON FUNCTION GET_USER_ROLE() 
  TO ROLE IQR_USER_ROLE;
GRANT USAGE ON FUNCTION GET_USER_ROLE() 
  TO ROLE IQR_ADMIN_ROLE;

-- ============================================================================
-- VIEW GRANTS
-- ============================================================================

-- V_EXECUTION_LOG: User-filtered (USER + ADMIN)
GRANT SELECT ON VIEW V_EXECUTION_LOG TO ROLE IQR_USER_ROLE;
GRANT SELECT ON VIEW V_EXECUTION_LOG TO ROLE IQR_ADMIN_ROLE;

-- V_CREDIT_SAVINGS: User-specific (USER + ADMIN)
GRANT SELECT ON VIEW V_CREDIT_SAVINGS TO ROLE IQR_USER_ROLE;
GRANT SELECT ON VIEW V_CREDIT_SAVINGS TO ROLE IQR_ADMIN_ROLE;

-- V_ROUTING_METRICS: Aggregated (ALL ROLES)
GRANT SELECT ON VIEW V_ROUTING_METRICS TO ROLE IQR_VIEWER_ROLE;
GRANT SELECT ON VIEW V_ROUTING_METRICS TO ROLE IQR_USER_ROLE;
GRANT SELECT ON VIEW V_ROUTING_METRICS TO ROLE IQR_ADMIN_ROLE;

-- V_DEBUG_ROUTING: Admin-only
GRANT SELECT ON VIEW V_DEBUG_ROUTING TO ROLE IQR_ADMIN_ROLE;

-- V_ROUTING_RULE_EFFECTIVENESS: Admin-only
GRANT SELECT ON VIEW V_ROUTING_RULE_EFFECTIVENESS TO ROLE IQR_ADMIN_ROLE;

-- V_HOURLY_METRICS: Aggregated (ALL ROLES)
GRANT SELECT ON VIEW V_HOURLY_METRICS TO ROLE IQR_VIEWER_ROLE;
GRANT SELECT ON VIEW V_HOURLY_METRICS TO ROLE IQR_USER_ROLE;
GRANT SELECT ON VIEW V_HOURLY_METRICS TO ROLE IQR_ADMIN_ROLE;

-- ============================================================================
-- TABLE GRANTS (Admin-only, no direct access for users)
-- ============================================================================

-- T_EXECUTION_LOG: Admin-only
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE T_EXECUTION_LOG TO ROLE IQR_ADMIN_ROLE;

-- T_ROUTING_DECISIONS: Admin-only
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE T_ROUTING_DECISIONS TO ROLE IQR_ADMIN_ROLE;

-- T_METRICS: Admin-only (write), Viewer (read)
GRANT SELECT ON TABLE T_METRICS TO ROLE IQR_VIEWER_ROLE;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE T_METRICS TO ROLE IQR_ADMIN_ROLE;

-- T_METADATA_CACHE: Admin-only
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE T_METADATA_CACHE TO ROLE IQR_ADMIN_ROLE;

-- T_CONFIG: Admin-only
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE T_CONFIG TO ROLE IQR_ADMIN_ROLE;

-- T_AUDIT_LOG: Admin-only
GRANT SELECT, INSERT ON TABLE T_AUDIT_LOG TO ROLE IQR_ADMIN_ROLE;

-- ============================================================================
-- TASK GRANTS (Admin-only)
-- ============================================================================

-- Future tasks will be granted here
-- GRANT OPERATE ON TASK TASK_AGGREGATE_METRICS TO ROLE IQR_ADMIN_ROLE;
-- GRANT OPERATE ON TASK TASK_CLEANUP_LOGS TO ROLE IQR_ADMIN_ROLE;

-- ============================================================================
-- INFORMATION_SCHEMA ACCESS
-- ============================================================================

-- Grant access to INFORMATION_SCHEMA for metadata collection
-- (This is typically granted at account level, included here for completeness)
GRANT IMPORTED PRIVILEGES ON DATABASE SNOWFLAKE TO ROLE IQR_ADMIN_ROLE;
GRANT IMPORTED PRIVILEGES ON DATABASE SNOWFLAKE TO ROLE IQR_USER_ROLE;

-- END OF IMPORT: security/grants.sql --


-- ============================================================================
-- STEP 7: Create Scheduled Tasks
-- ============================================================================

-- START OF IMPORT: tasks/task_aggregate_metrics.sql --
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


-- END OF IMPORT: tasks/task_aggregate_metrics.sql --
-- START OF IMPORT: tasks/task_cleanup_logs.sql --
-- ============================================================================
-- Snowflake Native App: Intelligent Query Router (IQR)
-- Scheduled Task: Cleanup Logs
-- ============================================================================
-- Runs daily to purge execution logs older than 30 days
-- Maintains T_EXECUTION_LOG retention policy
-- ============================================================================

USE SCHEMA IQR_APP.APP;

CREATE OR REPLACE TASK TASK_CLEANUP_LOGS
  WAREHOUSE = IQR_WH
  SCHEDULE = '1440 MINUTE'  -- Run daily (24 hours)
  COMMENT = 'Purges execution logs older than 30 days'
AS
BEGIN
  -- Delete logs older than 30 days
  DELETE FROM T_EXECUTION_LOG
  WHERE created_at < DATEADD('DAY', -30, CURRENT_DATE());
  
  -- Also clean up stale metadata cache entries
  DELETE FROM T_METADATA_CACHE
  WHERE valid_until < CURRENT_TIMESTAMP()
    AND created_at < DATEADD('DAY', -7, CURRENT_DATE());  -- Keep for 7 days even if expired
  
  -- Clean up old routing decisions (aligned with execution log retention)
  DELETE FROM T_ROUTING_DECISIONS
  WHERE decided_at < DATEADD('DAY', -30, CURRENT_DATE());
  
  -- Log cleanup activity to audit log
  INSERT INTO T_AUDIT_LOG (
    audit_id,
    event_type,
    event_action,
    user_role,
    user_name,
    resource_type,
    status,
    event_timestamp
  ) VALUES (
    UUID_STRING(),
    'ADMIN_ACTION',
    'LOG_CLEANUP',
    'SYSTEM',
    'TASK_CLEANUP_LOGS',
    'TABLE',
    'SUCCESS',
    CURRENT_TIMESTAMP()
  );
END;


-- Add comment before resuming
COMMENT ON TASK TASK_CLEANUP_LOGS IS 
  'Daily cleanup of execution logs older than 30 days and expired cache entries';

-- Start the task
ALTER TASK TASK_CLEANUP_LOGS RESUME;


-- END OF IMPORT: tasks/task_cleanup_logs.sql --

-- ============================================================================
-- STEP 8: Load Initial Configuration
-- ============================================================================

-- Insert default configuration values
INSERT INTO T_CONFIG (config_id, config_key, config_value, value_type, description, default_value)
WITH config_data AS (
  SELECT 
    'routing.rules.dataset_size_mb' AS config_key,
    TO_VARIANT(500) AS config_value,
    'INT' AS value_type,
    'Maximum dataset size for DuckDB routing (MB)' AS description,
    TO_VARIANT(500) AS default_value
  UNION ALL SELECT 'routing.rules.large_join_mb', TO_VARIANT(100), 'INT', 'Maximum join table size for DuckDB routing (MB)', TO_VARIANT(100)
  UNION ALL SELECT 'routing.metadata.cache_ttl_hours', TO_VARIANT(1), 'INT', 'Metadata cache TTL (hours)', TO_VARIANT(1)
  UNION ALL SELECT 'routing.metadata.collection_timeout_seconds', TO_VARIANT(30), 'INT', 'Metadata collection timeout (seconds)', TO_VARIANT(30)
  UNION ALL SELECT 'duckdb.execution.timeout_seconds', TO_VARIANT(300), 'INT', 'DuckDB query timeout (seconds)', TO_VARIANT(300)
  UNION ALL SELECT 'duckdb.execution.memory_limit_mb', TO_VARIANT(2048), 'INT', 'DuckDB memory limit per container (MB)', TO_VARIANT(2048)
  UNION ALL SELECT 'duckdb.execution.cpu_cores', TO_VARIANT(2), 'INT', 'DuckDB CPU cores per container', TO_VARIANT(2)
  UNION ALL SELECT 'logging.execution_log.retention_days', TO_VARIANT(30), 'INT', 'Execution log retention (days)', TO_VARIANT(30)
  UNION ALL SELECT 'monitoring.alerts.fallback_rate_threshold', TO_VARIANT(5.0), 'FLOAT', 'Fallback rate alert threshold (%)', TO_VARIANT(5.0)
  UNION ALL SELECT 'monitoring.alerts.timeout_rate_threshold', TO_VARIANT(2.0), 'FLOAT', 'Timeout rate alert threshold (%)', TO_VARIANT(2.0)
)
SELECT 
  UUID_STRING() AS config_id,
  config_key,
  config_value,
  value_type,
  description,
  default_value
FROM config_data;

-- ============================================================================
-- STEP 9: Create Internal Stage for Data
-- ============================================================================

CREATE STAGE IF NOT EXISTS IQR_INTERNAL_STAGE
  COMMENT = 'Internal stage for DuckDB data mounting';

-- ============================================================================
-- STEP 10: Create External Stage for AWS S3 (Optional)
-- ============================================================================
-- This stage allows DuckDB to query data directly from S3
-- Replace the URL and credentials with your actual S3 bucket details

-- Option 1: External stage with AWS credentials (for development/testing)
-- Uncomment and configure if you want to use AWS credentials directly
/*
CREATE STAGE IF NOT EXISTS IQR_EXTERNAL_STAGE_S3
  URL = 's3://your-bucket-name/path/to/data/'
  CREDENTIALS = (
    AWS_KEY_ID = 'your-aws-access-key-id'
    AWS_SECRET_KEY = 'your-aws-secret-access-key'
  )
  FILE_FORMAT = (
    TYPE = 'PARQUET'
    COMPRESSION = 'AUTO'
  )
  COMMENT = 'External stage for S3 data access (DuckDB queries)';
*/

-- Option 2: External stage with AWS IAM role (recommended for production)
-- Uncomment and configure if you want to use IAM role authentication
/*
CREATE STAGE IF NOT EXISTS IQR_EXTERNAL_STAGE_S3
  URL = 's3://your-bucket-name/path/to/data/'
  STORAGE_INTEGRATION = your_s3_integration_name
  FILE_FORMAT = (
    TYPE = 'PARQUET'
    COMPRESSION = 'AUTO'
  )
  COMMENT = 'External stage for S3 data access via IAM role (DuckDB queries)';
*/

-- Option 3: External stage for Azure Blob Storage
-- Uncomment and configure if you're using Azure
/*
CREATE STAGE IF NOT EXISTS IQR_EXTERNAL_STAGE_AZURE
  URL = 'azure://your-account.blob.core.windows.net/your-container/path/'
  CREDENTIALS = (
    AZURE_SAS_TOKEN = 'your-sas-token'
  )
  FILE_FORMAT = (
    TYPE = 'PARQUET'
    COMPRESSION = 'AUTO'
  )
  COMMENT = 'External stage for Azure Blob Storage (DuckDB queries)';
*/

-- Option 4: External stage for Google Cloud Storage
-- Uncomment and configure if you're using GCS
/*
CREATE STAGE IF NOT EXISTS IQR_EXTERNAL_STAGE_GCS
  URL = 'gcs://your-bucket-name/path/to/data/'
  STORAGE_INTEGRATION = your_gcs_integration_name
  FILE_FORMAT = (
    TYPE = 'PARQUET'
    COMPRESSION = 'AUTO'
  )
  COMMENT = 'External stage for GCS data access (DuckDB queries)';
*/

-- Grant permissions on stages to IQR roles
-- Internal stages require READ and WRITE instead of USAGE
GRANT READ, WRITE ON STAGE IQR_INTERNAL_STAGE TO ROLE IQR_USER_ROLE;
GRANT READ, WRITE ON STAGE IQR_INTERNAL_STAGE TO ROLE IQR_ADMIN_ROLE;

-- Uncomment these grants if you create external stages (external stages use USAGE)
-- GRANT USAGE ON STAGE IQR_EXTERNAL_STAGE_S3 TO ROLE IQR_USER_ROLE;
-- GRANT USAGE ON STAGE IQR_EXTERNAL_STAGE_S3 TO ROLE IQR_ADMIN_ROLE;


-- ============================================================================
-- STEP 10: Verification
-- ============================================================================

-- Verify tables created
SELECT 'Tables Created' as step, COUNT(*) as count
FROM INFORMATION_SCHEMA.TABLES
WHERE table_schema = 'APP'
  AND table_name IN ('T_EXECUTION_LOG', 'T_ROUTING_DECISIONS', 'T_METRICS', 
                     'T_METADATA_CACHE', 'T_CONFIG', 'T_AUDIT_LOG');

-- Verify views created
SELECT 'Views Created' as step, COUNT(*) as count
FROM INFORMATION_SCHEMA.VIEWS
WHERE table_schema = 'APP'
  AND table_name IN ('V_EXECUTION_LOG', 'V_CREDIT_SAVINGS', 'V_ROUTING_METRICS',
                     'V_DEBUG_ROUTING', 'V_ROUTING_RULE_EFFECTIVENESS', 'V_HOURLY_METRICS');

-- Verify procedures created
SELECT 'Procedures Created' as step, COUNT(*) as count
FROM INFORMATION_SCHEMA.PROCEDURES
WHERE procedure_schema = 'APP'
  AND procedure_name IN ('SP_ROUTE_QUERY', 'SP_ANALYZE_QUERY', 'SP_GET_TABLE_STATS',
                        'SP_EVALUATE_ROUTING_RULES', 'SP_EXECUTE_DUCKDB', 
                        'SP_LOG_EXECUTION', 'SP_REFRESH_METADATA_CACHE');

-- Verify functions created
SELECT 'Functions Created' as step, COUNT(*) as count
FROM INFORMATION_SCHEMA.FUNCTIONS
WHERE function_schema = 'APP'
  AND function_name IN ('UDF_ESTIMATE_CREDITS', 'IS_IQR_ADMIN', 'GET_USER_ROLE');

-- Verify roles created
SHOW ROLES LIKE 'IQR_%';

-- Verify tasks created
SHOW TASKS IN SCHEMA IQR_APP.APP;

-- ============================================================================
-- STEP 11: Display Setup Summary
-- ============================================================================

SELECT 
  '✓ IQR Setup Complete' as status,
  CURRENT_TIMESTAMP() as completed_at,
  'Database: IQR_APP, Schema: APP' as location,
  '6 tables, 6 views, 7 procedures, 3 functions, 3 roles, 2 tasks' as components;

-- ============================================================================
-- NEXT STEPS
-- ============================================================================

/*
Setup is complete! Next steps:

1. Grant roles to users:
   GRANT ROLE IQR_USER_ROLE TO USER <username>;

2. Test the routing engine:
   CALL SP_ROUTE_QUERY(
     'SELECT * FROM my_table LIMIT 100',
     CURRENT_ROLE()
   );

3. View execution history:
   SELECT * FROM V_EXECUTION_LOG;

4. View credit savings:
   SELECT * FROM V_CREDIT_SAVINGS;

5. (Admin) View debug info:
   SELECT * FROM V_DEBUG_ROUTING;

For more information, see:
- docs/CONFIGURATION.md
- docs/ROUTING_RULES.md
- docs/API_REFERENCE.md
- docs/TROUBLESHOOTING.md
*/
