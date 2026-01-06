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
