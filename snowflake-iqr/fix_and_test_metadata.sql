-- ============================================================================
-- Complete Fix and Test for Metadata Cache Issue
-- ============================================================================
-- This script will:
-- 1. Clear all bad cache data
-- 2. Update SP_ROUTE_QUERY with the fixed version
-- 3. Test with various queries to verify correct metadata
-- ============================================================================

USE ROLE IQR_ADMIN_ROLE;
USE SCHEMA IQR_APP.APP;

-- ============================================================================
-- STEP 1: Clear Bad Cache Data
-- ============================================================================

SELECT '========================================' AS divider;
SELECT 'STEP 1: Clearing metadata cache...' AS status;
SELECT '========================================' AS divider;

DELETE FROM T_METADATA_CACHE;

SELECT 'Cache cleared!' AS status;
SELECT ROW_COUNT() AS rows_deleted;

-- ============================================================================
-- STEP 2: Verify Current Table Sizes in INFORMATION_SCHEMA
-- ============================================================================

SELECT '========================================' AS divider;
SELECT 'STEP 2: Actual table sizes from INFORMATION_SCHEMA' AS status;
SELECT '========================================' AS divider;

SELECT 
    table_name,
    bytes,
    ROUND(bytes / (1024.0 * 1024.0), 2) AS size_mb,
    row_count
FROM IQR_APP.INFORMATION_SCHEMA.TABLES
WHERE table_schema = 'APP'
  AND table_name IN ('T_CONFIG', 'T_EXECUTION_LOG', 'T_METADATA_CACHE', 'T_ROUTING_DECISIONS')
ORDER BY table_name;

-- ============================================================================
-- STEP 3: Update SP_ROUTE_QUERY
-- ============================================================================

SELECT '========================================' AS divider;
SELECT 'STEP 3: Updating SP_ROUTE_QUERY...' AS status;
SELECT '========================================' AS divider;

-- You need to copy the SP_ROUTE_QUERY definition from setup_flattened.sql
-- Search for "CREATE OR REPLACE PROCEDURE SP_ROUTE_QUERY" and run that entire block

-- For now, let's verify the current version
SELECT 'Please run the SP_ROUTE_QUERY definition from setup_flattened.sql' AS instruction;
SELECT 'Search for: CREATE OR REPLACE PROCEDURE SP_ROUTE_QUERY' AS search_term;

-- ============================================================================
-- STEP 4: Test Routing with Different Queries
-- ============================================================================

SELECT '========================================' AS divider;
SELECT 'STEP 4: Testing routing with various queries...' AS status;
SELECT '========================================' AS divider;

-- Test 1: Simple query on T_CONFIG (should be small, route to DuckDB)
SELECT 'Test 1: Query on T_CONFIG' AS test;
CALL SP_ROUTE_QUERY('SELECT * FROM T_CONFIG', CURRENT_ROLE());

-- Test 2: Query with explicit schema
SELECT 'Test 2: Query with explicit schema' AS test;
CALL SP_ROUTE_QUERY('SELECT * FROM APP.T_CONFIG LIMIT 10', CURRENT_ROLE());

-- Test 3: Query with full path
SELECT 'Test 3: Query with full database.schema.table' AS test;
CALL SP_ROUTE_QUERY('SELECT * FROM IQR_APP.APP.T_CONFIG WHERE config_key LIKE ''%dataset%''', CURRENT_ROLE());

-- ============================================================================
-- STEP 5: Verify Metadata Cache Now Has Correct Values
-- ============================================================================

SELECT '========================================' AS divider;
SELECT 'STEP 5: Checking metadata cache (should show correct sizes now)' AS status;
SELECT '========================================' AS divider;

SELECT 
    cache_key,
    table_name,
    table_bytes,
    ROUND(table_bytes / (1024.0 * 1024.0), 2) AS size_mb_cached,
    row_count,
    source,
    cached_at,
    valid_until
FROM T_METADATA_CACHE
ORDER BY cached_at DESC;

-- ============================================================================
-- STEP 6: Compare Cache vs Actual
-- ============================================================================

SELECT '========================================' AS divider;
SELECT 'STEP 6: Comparison - Cache vs Actual' AS status;
SELECT '========================================' AS divider;

SELECT 
    i.table_name,
    i.bytes AS actual_bytes,
    ROUND(i.bytes / (1024.0 * 1024.0), 2) AS actual_size_mb,
    c.table_bytes AS cached_bytes,
    ROUND(c.table_bytes / (1024.0 * 1024.0), 2) AS cached_size_mb,
    c.source,
    CASE 
        WHEN i.bytes = c.table_bytes THEN '✓ MATCH'
        WHEN c.source = 'ESTIMATE' THEN '⚠ ESTIMATE (not found)'
        ELSE '✗ MISMATCH'
    END AS status
FROM IQR_APP.INFORMATION_SCHEMA.TABLES i
LEFT JOIN T_METADATA_CACHE c 
    ON UPPER(i.table_name) = UPPER(c.table_name)
    AND c.schema_name = 'APP'
WHERE i.table_schema = 'APP'
  AND i.table_name IN ('T_CONFIG', 'T_EXECUTION_LOG', 'T_METADATA_CACHE')
ORDER BY i.table_name;

-- ============================================================================
-- STEP 7: Check Execution Log
-- ============================================================================

SELECT '========================================' AS divider;
SELECT 'STEP 7: Recent execution log entries' AS status;
SELECT '========================================' AS divider;

SELECT 
    execution_id,
    target_engine,
    routing_confidence,
    routing_reason,
    estimated_credit_saved,
    status,
    created_at
FROM T_EXECUTION_LOG
ORDER BY created_at DESC
LIMIT 5;

-- ============================================================================
-- FINAL SUMMARY
-- ============================================================================

SELECT '========================================' AS divider;
SELECT 'FINAL SUMMARY' AS status;
SELECT '========================================' AS divider;

SELECT 
    'Total cache entries' AS metric,
    COUNT(*) AS value
FROM T_METADATA_CACHE

UNION ALL

SELECT 
    'Entries from INFORMATION_SCHEMA',
    COUNT(*)
FROM T_METADATA_CACHE
WHERE source = 'INFORMATION_SCHEMA'

UNION ALL

SELECT 
    'Entries from ESTIMATE (fallback)',
    COUNT(*)
FROM T_METADATA_CACHE
WHERE source = 'ESTIMATE';

SELECT '========================================' AS divider;
SELECT 'If you see ESTIMATE entries, check the error messages in the cache table' AS note;
SELECT '========================================' AS divider;
