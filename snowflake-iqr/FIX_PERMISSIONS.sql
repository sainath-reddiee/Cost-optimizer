-- ============================================================================
-- FIX: Grant Permissions to User
-- ============================================================================
-- Run this script in Snowflake Worksheet as ACCOUNTADMIN or SECURITYADMIN
-- ============================================================================

-- 1. Use Security Admin role (or Account Admin)
USE ROLE SECURITYADMIN;

-- 2. Grant the IQR Admin role to your user
-- Replace SAINATH with your actual Snowflake username if different
GRANT ROLE IQR_ADMIN_ROLE TO USER "SAINATH";

-- 3. Verify it worked
SHOW GRANTS TO USER "SAINATH";

-- ============================================================================
-- Troubleshooting
-- ============================================================================
-- If you still get errors, try running these commands too:
-- USE ROLE ACCOUNTADMIN;
-- GRANT USAGE ON WAREHOUSE IQR_WH TO ROLE IQR_ADMIN_ROLE;
-- GRANT USAGE ON DATABASE IQR_APP TO ROLE IQR_ADMIN_ROLE;
-- GRANT USAGE ON SCHEMA IQR_APP.APP TO ROLE IQR_ADMIN_ROLE;
