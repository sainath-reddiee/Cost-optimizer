-- ============================================================================
-- FINAL FIX: Complete Metadata Cache Resolution
-- ============================================================================
-- This script will definitively fix the metadata cache issue
-- ============================================================================

USE ROLE IQR_ADMIN_ROLE;
USE SCHEMA IQR_APP.APP;

-- ============================================================================
-- STEP 1: Drop and recreate SP_ROUTE_QUERY with the complete fix
-- ============================================================================

SELECT '========================================' AS divider;
SELECT 'STEP 1: Updating SP_ROUTE_QUERY with complete fix...' AS status;
SELECT '========================================' AS divider;

-- Copy the entire SP_ROUTE_QUERY definition from setup_flattened.sql
-- Search for: "CREATE OR REPLACE PROCEDURE SP_ROUTE_QUERY"
-- Run the entire procedure block

SELECT 'Please run SP_ROUTE_QUERY from setup_flattened.sql (lines ~1900-2200)' AS instruction;

-- ============================================================================
-- STEP 2: Clear ALL cache data
-- ============================================================================

SELECT '========================================' AS divider;
SELECT 'STEP 2: Clearing all cache entries...' AS status;
SELECT '========================================' AS divider;

TRUNCATE TABLE T_METADATA_CACHE;

SELECT 'Cache cleared!' AS status;

-- ============================================================================
-- STEP 3: Test routing and verify cache is populated correctly
-- ============================================================================

SELECT '========================================' AS divider;
SELECT 'STEP 3: Testing routing (this will populate cache)...' AS status;
SELECT '========================================' AS divider;

-- Test with T_CONFIG
CALL SP_ROUTE_QUERY('SELECT * FROM T_CONFIG', CURRENT_ROLE());

-- ============================================================================
-- STEP 4: Verify cache was populated with correct data
-- ============================================================================

SELECT '========================================' AS divider;
SELECT 'STEP 4: Verifying cache contents...' AS status;
SELECT '========================================' AS divider;

SELECT 
    cache_key,
    table_name,
    table_bytes,
    ROUND(table_bytes / (1024.0 * 1024.0), 4) AS size_mb,
    row_count,
    avg_row_width,
    source,
    is_stale,
    cached_at
FROM T_METADATA_CACHE
ORDER BY cached_at DESC;

-- ============================================================================
-- STEP 5: Compare with actual INFORMATION_SCHEMA
-- ============================================================================

SELECT '========================================' AS divider;
SELECT 'STEP 5: Comparison - Cache vs Actual (should match now!)' AS status;
SELECT '========================================' AS divider;

SELECT 
    'T_CONFIG' AS table_name,
    i.bytes AS actual_bytes,
    ROUND(i.bytes / (1024.0 * 1024.0), 4) AS actual_size_mb,
    c.table_bytes AS cached_bytes,
    ROUND(c.table_bytes / (1024.0 * 1024.0), 4) AS cached_size_mb,
    i.row_count AS actual_rows,
    c.row_count AS cached_rows,
    c.source,
    CASE 
        WHEN i.bytes = c.table_bytes AND i.row_count = c.row_count THEN '✓ PERFECT MATCH'
        WHEN ABS(i.bytes - c.table_bytes) < 1000 THEN '✓ CLOSE MATCH (< 1KB diff)'
        WHEN c.source = 'ESTIMATE' THEN '✗ USING ESTIMATE (1000 MB)'
        ELSE '✗ MISMATCH'
    END AS match_status
FROM IQR_APP.INFORMATION_SCHEMA.TABLES i
LEFT JOIN T_METADATA_CACHE c 
    ON c.cache_key = 'IQR_APP:APP:T_CONFIG'
WHERE i.table_schema = 'APP'
  AND i.table_name = 'T_CONFIG';

-- ============================================================================
-- STEP 6: Test routing decision
-- ============================================================================

SELECT '========================================' AS divider;
SELECT 'STEP 6: Checking routing decision...' AS status;
SELECT '========================================' AS divider;

-- Check the last routing decision
SELECT 
    execution_id,
    target_engine,
    routing_confidence,
    routing_reason,
    estimated_credit_saved,
    JSON_EXTRACT_PATH_TEXT(metadata_snapshot, 'total_dataset_size_mb') AS dataset_size_mb,
    status,
    created_at
FROM T_EXECUTION_LOG
ORDER BY created_at DESC
LIMIT 1;

-- ============================================================================
-- STEP 7: Final validation
-- ============================================================================

SELECT '========================================' AS divider;
SELECT 'STEP 7: Final Validation' AS divider;
SELECT '========================================' AS divider;

SELECT 
    CASE 
        WHEN COUNT(*) = 0 THEN '✗ FAILED: No cache entries created'
        WHEN SUM(CASE WHEN source = 'ESTIMATE' THEN 1 ELSE 0 END) > 0 THEN '⚠ WARNING: Some tables using ESTIMATE'
        WHEN SUM(CASE WHEN table_bytes IS NULL OR table_bytes = 0 THEN 1 ELSE 0 END) > 0 THEN '✗ FAILED: NULL or 0 bytes in cache'
        ELSE '✓ SUCCESS: All cache entries valid!'
    END AS validation_result,
    COUNT(*) AS total_cache_entries,
    SUM(CASE WHEN source = 'INFORMATION_SCHEMA' THEN 1 ELSE 0 END) AS from_info_schema,
    SUM(CASE WHEN source = 'ESTIMATE' THEN 1 ELSE 0 END) AS from_estimate,
    SUM(CASE WHEN table_bytes > 0 THEN 1 ELSE 0 END) AS valid_sizes
FROM T_METADATA_CACHE;

SELECT '========================================' AS divider;
SELECT 'If validation shows SUCCESS, the metadata cache is working correctly!' AS note;
SELECT 'If not, check for SQL errors in the procedure execution.' AS note2;
SELECT '========================================' AS divider;
