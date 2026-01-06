-- ============================================================================
-- Clear Bad Metadata Cache and Update SP_ROUTE_QUERY
-- ============================================================================
-- This script:
-- 1. Clears the incorrect metadata cache entries
-- 2. Updates SP_ROUTE_QUERY with the fixed version
-- 3. Tests the routing with correct metadata
-- ============================================================================

USE ROLE IQR_ADMIN_ROLE;
USE SCHEMA IQR_APP.APP;

-- ============================================================================
-- STEP 1: Clear Bad Cache Data
-- ============================================================================

SELECT 'Clearing metadata cache...' AS status;

-- Delete all cache entries (they will be rebuilt correctly)
DELETE FROM T_METADATA_CACHE;

SELECT 'Cache cleared successfully!' AS status;

-- ============================================================================
-- STEP 2: Update SP_ROUTE_QUERY (copy from setup_flattened.sql)
-- ============================================================================

-- Search for "CREATE OR REPLACE PROCEDURE SP_ROUTE_QUERY" in setup_flattened.sql
-- and copy the entire procedure definition here, then run it

SELECT 'Please update SP_ROUTE_QUERY from setup_flattened.sql' AS status;

-- ============================================================================
-- STEP 3: Test with Correct Metadata
-- ============================================================================

SELECT 'Testing routing with cleared cache...' AS status;

-- Test query
CALL SP_ROUTE_QUERY('SELECT * FROM T_CONFIG', CURRENT_ROLE());

-- Check the metadata cache - should now show correct sizes
SELECT 
    table_name,
    table_bytes,
    table_bytes / (1024 * 1024) AS size_mb,
    row_count,
    source,
    cached_at
FROM T_METADATA_CACHE
ORDER BY cached_at DESC;

-- Verify T_CONFIG actual size
SELECT 
    table_name,
    bytes,
    bytes / (1024 * 1024) AS size_mb,
    row_count
FROM IQR_APP.INFORMATION_SCHEMA.TABLES
WHERE table_name = 'T_CONFIG';

SELECT 'Test complete! Check the results above.' AS status;
