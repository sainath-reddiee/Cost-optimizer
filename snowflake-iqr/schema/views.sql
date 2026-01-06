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
