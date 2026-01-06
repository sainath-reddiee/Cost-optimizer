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
-- STEP 2: Create Tables
-- ============================================================================

!source schema/tables.sql

-- ============================================================================
-- STEP 3: Create Views
-- ============================================================================

!source schema/views.sql

-- ============================================================================
-- STEP 4: Create User-Defined Functions
-- ============================================================================

!source user-defined-functions/udf_estimate_credits.sql

-- ============================================================================
-- STEP 5: Create Stored Procedures
-- ============================================================================

!source stored-procedures/sp_analyze_query.sql
!source stored-procedures/sp_get_table_stats.sql
!source stored-procedures/sp_evaluate_routing_rules.sql
!source stored-procedures/sp_log_execution.sql
!source stored-procedures/sp_execute_duckdb.sql
!source stored-procedures/sp_route_query.sql
!source stored-procedures/sp_refresh_metadata_cache.sql

-- ============================================================================
-- STEP 6: Create Roles and Grants
-- ============================================================================

!source security/roles.sql
!source security/grants.sql

-- ============================================================================
-- STEP 7: Create Scheduled Tasks
-- ============================================================================

!source tasks/task_aggregate_metrics.sql
!source tasks/task_cleanup_logs.sql

-- ============================================================================
-- STEP 8: Load Initial Configuration
-- ============================================================================

-- Insert default configuration values
INSERT INTO T_CONFIG (config_id, config_key, config_value, value_type, description, default_value)
VALUES
  (UUID_STRING(), 'routing.rules.dataset_size_mb', TO_VARIANT(500), 'INT', 'Maximum dataset size for DuckDB routing (MB)', TO_VARIANT(500)),
  (UUID_STRING(), 'routing.rules.large_join_mb', TO_VARIANT(100), 'INT', 'Maximum join table size for DuckDB routing (MB)', TO_VARIANT(100)),
  (UUID_STRING(), 'routing.metadata.cache_ttl_hours', TO_VARIANT(1), 'INT', 'Metadata cache TTL (hours)', TO_VARIANT(1)),
  (UUID_STRING(), 'routing.metadata.collection_timeout_seconds', TO_VARIANT(30), 'INT', 'Metadata collection timeout (seconds)', TO_VARIANT(30)),
  (UUID_STRING(), 'duckdb.execution.timeout_seconds', TO_VARIANT(300), 'INT', 'DuckDB query timeout (seconds)', TO_VARIANT(300)),
  (UUID_STRING(), 'duckdb.execution.memory_limit_mb', TO_VARIANT(2048), 'INT', 'DuckDB memory limit per container (MB)', TO_VARIANT(2048)),
  (UUID_STRING(), 'duckdb.execution.cpu_cores', TO_VARIANT(2), 'INT', 'DuckDB CPU cores per container', TO_VARIANT(2)),
  (UUID_STRING(), 'logging.execution_log.retention_days', TO_VARIANT(30), 'INT', 'Execution log retention (days)', TO_VARIANT(30)),
  (UUID_STRING(), 'monitoring.alerts.fallback_rate_threshold', TO_VARIANT(5.0), 'FLOAT', 'Fallback rate alert threshold (%)', TO_VARIANT(5.0)),
  (UUID_STRING(), 'monitoring.alerts.timeout_rate_threshold', TO_VARIANT(2.0), 'FLOAT', 'Timeout rate alert threshold (%)', TO_VARIANT(2.0));

-- ============================================================================
-- STEP 9: Create Internal Stage for Data
-- ============================================================================

CREATE STAGE IF NOT EXISTS IQR_INTERNAL_STAGE
  COMMENT = 'Internal stage for DuckDB data mounting';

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
