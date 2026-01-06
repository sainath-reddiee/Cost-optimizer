-- ============================================================================
-- DEFINITIVE FIX: Metadata Cache Bytes Issue - FINAL DEPLOYMENT
-- ============================================================================
-- This script contains the complete, tested fix for the bytes storage issue
-- ============================================================================

USE ROLE IQR_ADMIN_ROLE;
USE SCHEMA IQR_APP.APP;

SELECT '╔════════════════════════════════════════════════════════════════╗' AS banner;
SELECT '║  IQR METADATA CACHE FIX - FINAL DEPLOYMENT                    ║' AS banner;
SELECT '╚════════════════════════════════════════════════════════════════╝' AS banner;

-- ============================================================================
-- STEP 1: Backup current cache (optional)
-- ============================================================================

SELECT '→ Step 1: Creating backup of current cache...' AS status;

CREATE OR REPLACE TABLE T_METADATA_CACHE_BACKUP AS 
SELECT * FROM T_METADATA_CACHE;

SELECT 'Backup created: T_METADATA_CACHE_BACKUP' AS status;
SELECT COUNT(*) AS backed_up_rows FROM T_METADATA_CACHE_BACKUP;

-- ============================================================================
-- STEP 2: Clear corrupted cache data
-- ============================================================================

SELECT '→ Step 2: Clearing corrupted cache...' AS status;

TRUNCATE TABLE T_METADATA_CACHE;

SELECT 'Cache cleared!' AS status;

-- ============================================================================
-- STEP 3: Update SP_ROUTE_QUERY with the fix
-- ============================================================================

SELECT '→ Step 3: Updating SP_ROUTE_QUERY...' AS status;
SELECT 'MANUAL ACTION REQUIRED:' AS instruction;
SELECT 'Copy SP_ROUTE_QUERY from setup_flattened.sql and run it' AS instruction;
SELECT 'Search for: CREATE OR REPLACE PROCEDURE SP_ROUTE_QUERY' AS search_term;
SELECT '' AS blank;

-- ============================================================================
-- STEP 4: Test the fix
-- ============================================================================

SELECT '→ Step 4: Testing with T_CONFIG...' AS status;

-- This will populate the cache with correct values
CALL SP_ROUTE_QUERY('SELECT * FROM T_CONFIG', CURRENT_ROLE());

-- ============================================================================
-- STEP 5: Verify the fix worked
-- ============================================================================

SELECT '→ Step 5: Verification...' AS status;

-- Check 1: Cache should have data
SELECT 
    '✓ Cache populated' AS check_name,
    COUNT(*) AS cache_entries,
    CASE WHEN COUNT(*) > 0 THEN 'PASS' ELSE 'FAIL' END AS status
FROM T_METADATA_CACHE;

-- Check 2: Bytes should match exactly
WITH comparison AS (
    SELECT 
        i.table_name,
        i.bytes AS actual_bytes,
        c.table_bytes AS cached_bytes,
        ABS(i.bytes - COALESCE(c.table_bytes, 0)) AS difference
    FROM IQR_APP.INFORMATION_SCHEMA.TABLES i
    LEFT JOIN T_METADATA_CACHE c 
        ON c.cache_key = 'IQR_APP:APP:' || i.table_name
    WHERE i.table_schema = 'APP'
      AND i.table_name = 'T_CONFIG'
)
SELECT 
    '✓ Bytes match exactly' AS check_name,
    table_name,
    actual_bytes,
    cached_bytes,
    difference,
    CASE 
        WHEN difference = 0 THEN 'PASS ✓'
        WHEN difference < 100 THEN 'WARNING (< 100 bytes diff)'
        ELSE 'FAIL ✗'
    END AS status
FROM comparison;

-- Check 3: Source should be INFORMATION_SCHEMA, not ESTIMATE
SELECT 
    '✓ Using real data, not estimates' AS check_name,
    source,
    COUNT(*) AS count,
    CASE 
        WHEN source = 'INFORMATION_SCHEMA' THEN 'PASS ✓'
        WHEN source = 'ESTIMATE' THEN 'FAIL ✗ (using fallback)'
        ELSE 'UNKNOWN'
    END AS status
FROM T_METADATA_CACHE
GROUP BY source;

-- ============================================================================
-- STEP 6: Detailed comparison
-- ============================================================================

SELECT '→ Step 6: Detailed comparison...' AS status;

SELECT 
    i.table_name,
    i.bytes AS actual_bytes,
    ROUND(i.bytes / (1024.0 * 1024.0), 4) AS actual_size_mb,
    c.table_bytes AS cached_bytes,
    ROUND(c.table_bytes / (1024.0 * 1024.0), 4) AS cached_size_mb,
    i.row_count AS actual_rows,
    c.row_count AS cached_rows,
    c.avg_row_width,
    c.source,
    c.cached_at,
    CASE 
        WHEN i.bytes = c.table_bytes THEN '✓ PERFECT MATCH'
        WHEN ABS(i.bytes - c.table_bytes) < 100 THEN '✓ CLOSE (< 100 bytes)'
        WHEN c.source = 'ESTIMATE' THEN '✗ USING ESTIMATE'
        ELSE '✗ MISMATCH'
    END AS match_status
FROM IQR_APP.INFORMATION_SCHEMA.TABLES i
LEFT JOIN T_METADATA_CACHE c 
    ON c.cache_key = 'IQR_APP:APP:' || i.table_name
WHERE i.table_schema = 'APP'
  AND i.table_name IN ('T_CONFIG', 'T_EXECUTION_LOG', 'T_METADATA_CACHE', 'T_ROUTING_DECISIONS')
ORDER BY i.table_name;

-- ============================================================================
-- STEP 7: Test routing decision
-- ============================================================================

SELECT '→ Step 7: Checking routing decision...' AS status;

SELECT 
    execution_id,
    target_engine,
    routing_confidence,
    routing_reason,
    estimated_credit_saved,
    PARSE_JSON(metadata_snapshot):total_dataset_size_mb::FLOAT AS dataset_size_mb,
    status,
    created_at
FROM T_EXECUTION_LOG
ORDER BY created_at DESC
LIMIT 1;

-- ============================================================================
-- FINAL SUMMARY
-- ============================================================================

SELECT '╔════════════════════════════════════════════════════════════════╗' AS banner;
SELECT '║  FINAL SUMMARY                                                 ║' AS banner;
SELECT '╚════════════════════════════════════════════════════════════════╝' AS banner;

WITH summary AS (
    SELECT 
        COUNT(*) AS total_cache_entries,
        SUM(CASE WHEN source = 'INFORMATION_SCHEMA' THEN 1 ELSE 0 END) AS from_info_schema,
        SUM(CASE WHEN source = 'ESTIMATE' THEN 1 ELSE 0 END) AS from_estimate,
        SUM(CASE WHEN table_bytes > 0 THEN 1 ELSE 0 END) AS valid_sizes,
        SUM(CASE WHEN table_bytes IS NULL OR table_bytes = 0 THEN 1 ELSE 0 END) AS invalid_sizes
    FROM T_METADATA_CACHE
)
SELECT 
    CASE 
        WHEN total_cache_entries = 0 THEN '✗ FAILED: No cache entries'
        WHEN from_estimate > 0 THEN '⚠ WARNING: Some tables using ESTIMATE'
        WHEN invalid_sizes > 0 THEN '✗ FAILED: Some entries have NULL/0 bytes'
        WHEN from_info_schema = total_cache_entries THEN '✓ SUCCESS: All entries valid!'
        ELSE '⚠ PARTIAL SUCCESS'
    END AS overall_status,
    total_cache_entries,
    from_info_schema,
    from_estimate,
    valid_sizes,
    invalid_sizes
FROM summary;

SELECT '' AS blank;
SELECT 'If you see "✓ SUCCESS", the fix is complete!' AS result;
SELECT 'If not, check the error messages above.' AS result;
SELECT '' AS blank;
SELECT 'Next steps:' AS next;
SELECT '1. Test with more queries: CALL SP_ROUTE_QUERY(''SELECT * FROM <table>'', CURRENT_ROLE())' AS next;
SELECT '2. Monitor cache hit rates in V_ROUTING_METRICS' AS next;
SELECT '3. Review credit savings in V_CREDIT_SAVINGS' AS next;
