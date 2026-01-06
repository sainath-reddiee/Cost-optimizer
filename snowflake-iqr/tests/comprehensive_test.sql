-- ============================================================================
-- Snowflake Native App: Intelligent Query Router (IQR)
-- Comprehensive Test Suite
-- ============================================================================
-- This script tests all major components of the IQR system
-- Run this after deploying the setup_flattened.sql
-- ============================================================================

USE ROLE IQR_ADMIN_ROLE;
USE SCHEMA IQR_APP.APP;
USE WAREHOUSE IQR_WH;

-- ============================================================================
-- TEST 1: Verify All Objects Created
-- ============================================================================

SELECT '=== TEST 1: Object Creation Verification ===' AS test_section;

-- Check tables
SELECT 'Tables' AS object_type, COUNT(*) AS count
FROM INFORMATION_SCHEMA.TABLES
WHERE table_schema = 'APP'
  AND table_name IN ('T_EXECUTION_LOG', 'T_ROUTING_DECISIONS', 'T_METRICS', 
                     'T_METADATA_CACHE', 'T_CONFIG', 'T_AUDIT_LOG');

-- Check views
SELECT 'Views' AS object_type, COUNT(*) AS count
FROM INFORMATION_SCHEMA.VIEWS
WHERE table_schema = 'APP'
  AND table_name IN ('V_EXECUTION_LOG', 'V_CREDIT_SAVINGS', 'V_ROUTING_METRICS',
                     'V_DEBUG_ROUTING', 'V_ROUTING_RULE_EFFECTIVENESS', 'V_HOURLY_METRICS');

-- Check procedures
SELECT 'Procedures' AS object_type, COUNT(*) AS count
FROM INFORMATION_SCHEMA.PROCEDURES
WHERE procedure_schema = 'APP'
  AND procedure_name LIKE 'SP_%';

-- Check functions
SELECT 'Functions' AS object_type, COUNT(*) AS count
FROM INFORMATION_SCHEMA.FUNCTIONS
WHERE function_schema = 'APP';

-- Check roles
SHOW ROLES LIKE 'IQR_%';

-- Check stages
SHOW STAGES IN SCHEMA IQR_APP.APP;

-- ============================================================================
-- TEST 2: Configuration Verification
-- ============================================================================

SELECT '=== TEST 2: Configuration Check ===' AS test_section;

SELECT 
    config_key,
    config_value,
    value_type,
    description
FROM T_CONFIG
ORDER BY config_key;

-- ============================================================================
-- TEST 3: Test UDF - Credit Estimation
-- ============================================================================

SELECT '=== TEST 3: UDF Credit Estimation ===' AS test_section;

-- Test with different dataset sizes
SELECT 
    dataset_size_mb,
    UDF_ESTIMATE_CREDITS(dataset_size_mb) AS estimated_credits_saved
FROM (
    SELECT 10 AS dataset_size_mb
    UNION ALL SELECT 50
    UNION ALL SELECT 100
    UNION ALL SELECT 500
    UNION ALL SELECT 1000
);

-- ============================================================================
-- TEST 4: Test Query Analysis
-- ============================================================================

SELECT '=== TEST 4: Query Analysis ===' AS test_section;

-- Test 1: Simple SELECT
CALL SP_ANALYZE_QUERY('SELECT * FROM my_table LIMIT 100');

-- Test 2: Query with JOIN
CALL SP_ANALYZE_QUERY('SELECT a.*, b.* FROM table_a a JOIN table_b b ON a.id = b.id');

-- Test 3: Query with window function
CALL SP_ANALYZE_QUERY('SELECT *, ROW_NUMBER() OVER (PARTITION BY category ORDER BY date) FROM sales');

-- Test 4: Mutation query
CALL SP_ANALYZE_QUERY('INSERT INTO my_table VALUES (1, ''test'')');

-- ============================================================================
-- TEST 5: Test Routing Decision (End-to-End)
-- ============================================================================

SELECT '=== TEST 5: End-to-End Routing Tests ===' AS test_section;

-- Test 5a: Simple query (should route to DuckDB if table is small)
CALL SP_ROUTE_QUERY(
    'SELECT * FROM small_table LIMIT 100',
    CURRENT_ROLE()
);

-- Test 5b: Query with window function (should route to Snowflake)
CALL SP_ROUTE_QUERY(
    'SELECT *, ROW_NUMBER() OVER (ORDER BY id) FROM my_table',
    CURRENT_ROLE()
);

-- Test 5c: Mutation query (should route to Snowflake)
CALL SP_ROUTE_QUERY(
    'INSERT INTO my_table SELECT * FROM other_table',
    CURRENT_ROLE()
);

-- Test 5d: Complex aggregation (should route to Snowflake)
CALL SP_ROUTE_QUERY(
    'SELECT category, COUNT(*) FROM sales GROUP BY ROLLUP(category)',
    CURRENT_ROLE()
);

-- ============================================================================
-- TEST 6: Check Execution Logs
-- ============================================================================

SELECT '=== TEST 6: Execution Log Verification ===' AS test_section;

-- View recent executions
SELECT 
    execution_id,
    target_engine,
    routing_confidence,
    routing_reason,
    status,
    created_at
FROM V_EXECUTION_LOG
ORDER BY created_at DESC
LIMIT 10;

-- ============================================================================
-- TEST 7: Check Routing Metrics
-- ============================================================================

SELECT '=== TEST 7: Routing Metrics ===' AS test_section;

-- Overall metrics
SELECT 
    target_engine,
    status,
    execution_count,
    success_count,
    avg_routing_confidence,
    total_credits_saved
FROM V_ROUTING_METRICS
ORDER BY metric_date DESC
LIMIT 10;

-- ============================================================================
-- TEST 8: Debug Routing (Admin Only)
-- ============================================================================

SELECT '=== TEST 8: Debug Routing Details ===' AS test_section;

-- Detailed rule evaluations
SELECT 
    execution_id,
    target_engine,
    routing_confidence,
    rule_1_dataset_size_passed,
    rule_2_no_window_passed,
    rule_3_no_large_join_passed,
    rule_4_read_only_passed,
    rule_5_simple_ops_passed,
    rule_6_complete_metadata_passed,
    dataset_size_mb,
    created_at
FROM V_DEBUG_ROUTING
ORDER BY created_at DESC
LIMIT 10;

-- ============================================================================
-- TEST 9: Rule Effectiveness Analysis
-- ============================================================================

SELECT '=== TEST 9: Rule Effectiveness ===' AS test_section;

SELECT 
    rule_name,
    rule_order,
    rejections,
    total_evaluations,
    rejection_rate_pct
FROM V_ROUTING_RULE_EFFECTIVENESS
ORDER BY rule_order;

-- ============================================================================
-- TEST 10: Metadata Cache Performance
-- ============================================================================

SELECT '=== TEST 10: Metadata Cache ===' AS test_section;

-- Check cache entries
SELECT 
    database_name,
    schema_name,
    table_name,
    table_bytes / (1024 * 1024) AS size_mb,
    row_count,
    source,
    cached_at,
    valid_until,
    is_stale
FROM T_METADATA_CACHE
ORDER BY cached_at DESC
LIMIT 10;

-- ============================================================================
-- TEST 11: Test Metadata Refresh (Admin)
-- ============================================================================

SELECT '=== TEST 11: Metadata Cache Refresh ===' AS test_section;

-- Refresh metadata for current database
CALL SP_REFRESH_METADATA_CACHE(CURRENT_DATABASE(), NULL);

-- ============================================================================
-- TEST 12: Credit Savings Summary
-- ============================================================================

SELECT '=== TEST 12: Credit Savings Summary ===' AS test_section;

-- Per-user credit savings
SELECT 
    execution_date,
    total_executions,
    duckdb_count,
    snowflake_count,
    total_credits_saved,
    avg_credit_saved_per_query,
    success_rate_pct,
    duckdb_adoption_pct
FROM V_CREDIT_SAVINGS
ORDER BY execution_date DESC
LIMIT 7;  -- Last 7 days

-- ============================================================================
-- TEST 13: Hourly Metrics
-- ============================================================================

SELECT '=== TEST 13: Hourly Metrics ===' AS test_section;

SELECT 
    metric_hour,
    engine_used,
    status,
    execution_count,
    avg_runtime_seconds,
    p95_runtime_seconds,
    total_credits_saved,
    metadata_cache_hit_rate
FROM V_HOURLY_METRICS
ORDER BY metric_hour DESC
LIMIT 24;  -- Last 24 hours

-- ============================================================================
-- TEST 14: Task Status
-- ============================================================================

SELECT '=== TEST 14: Scheduled Tasks ===' AS test_section;

SHOW TASKS IN SCHEMA IQR_APP.APP;

-- Check task run history
SELECT 
    name,
    state,
    scheduled_time,
    completed_time,
    error_code,
    error_message
FROM TABLE(INFORMATION_SCHEMA.TASK_HISTORY(
    SCHEDULED_TIME_RANGE_START => DATEADD('hour', -24, CURRENT_TIMESTAMP()),
    TASK_NAME => 'TASK_AGGREGATE_METRICS'
))
ORDER BY scheduled_time DESC
LIMIT 10;

-- ============================================================================
-- TEST 15: Audit Log
-- ============================================================================

SELECT '=== TEST 15: Audit Log ===' AS test_section;

SELECT 
    event_type,
    event_action,
    user_role,
    resource_type,
    resource_name,
    status,
    event_timestamp
FROM T_AUDIT_LOG
ORDER BY event_timestamp DESC
LIMIT 10;

-- ============================================================================
-- TEST SUMMARY
-- ============================================================================

SELECT '=== TEST SUMMARY ===' AS test_section;

SELECT 
    'Total Executions' AS metric,
    COUNT(*) AS value
FROM T_EXECUTION_LOG

UNION ALL

SELECT 
    'DuckDB Routed',
    COUNT(*)
FROM T_EXECUTION_LOG
WHERE target_engine = 'DUCKDB'

UNION ALL

SELECT 
    'Snowflake Routed',
    COUNT(*)
FROM T_EXECUTION_LOG
WHERE target_engine = 'SNOWFLAKE'

UNION ALL

SELECT 
    'Success Rate %',
    ROUND(100.0 * SUM(CASE WHEN status = 'SUCCESS' THEN 1 ELSE 0 END) / COUNT(*), 2)
FROM T_EXECUTION_LOG

UNION ALL

SELECT 
    'Total Credits Saved',
    ROUND(SUM(estimated_credit_saved), 4)
FROM T_EXECUTION_LOG;

-- ============================================================================
-- END OF TESTS
-- ============================================================================

SELECT '=== ALL TESTS COMPLETED ===' AS test_section;
SELECT 'Review the results above to verify IQR is working correctly' AS message;
