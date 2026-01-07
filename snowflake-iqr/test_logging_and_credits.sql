-- ============================================================================
-- Test Script: Verify Logging and Credit Display Fixes
-- ============================================================================
-- This script tests both fixes:
-- 1. T_EXECUTION_LOG receives data correctly
-- 2. Credits display as "0.0020" not "2.0e-3"
-- ============================================================================

USE ROLE IQR_ADMIN_ROLE;
USE SCHEMA IQR_APP.APP;

-- ============================================================================
-- STEP 1: Check current state
-- ============================================================================
SELECT 'Current state of execution log:' AS status;
SELECT COUNT(*) AS current_row_count FROM T_EXECUTION_LOG;

-- ============================================================================
-- STEP 2: Update SP_ROUTE_QUERY
-- ============================================================================
SELECT '⚠ MANUAL ACTION REQUIRED:' AS instruction;
SELECT 'Copy SP_ROUTE_QUERY from setup_flattened.sql and run it' AS instruction;
SELECT 'Search for: CREATE OR REPLACE PROCEDURE SP_ROUTE_QUERY' AS search_term;
SELECT '' AS blank;

-- ============================================================================
-- STEP 3: Test with small dataset (should show clean credit number)
-- ============================================================================
SELECT 'Testing with small dataset...' AS status;

-- Clear cache to force fresh metadata collection
DELETE FROM T_METADATA_CACHE WHERE table_name = 'T_CONFIG';

-- Run routing
CALL SP_ROUTE_QUERY('SELECT * FROM T_CONFIG LIMIT 10', CURRENT_ROLE());

-- ============================================================================
-- STEP 4: Verify logging worked
-- ============================================================================
SELECT 'Checking if log entry was created...' AS status;

SELECT 
    execution_id,
    target_engine,
    routing_confidence,
    routing_reason,
    estimated_credit_saved,
    status,
    fallback_reason,
    created_at
FROM T_EXECUTION_LOG
ORDER BY created_at DESC
LIMIT 1;

-- ============================================================================
-- STEP 5: Verify credit display format
-- ============================================================================
SELECT 'Checking credit display format...' AS status;

WITH latest_log AS (
    SELECT 
        estimated_credit_saved,
        CASE 
            WHEN estimated_credit_saved::VARCHAR LIKE '%e%' THEN '✗ FAIL: Scientific notation detected'
            WHEN estimated_credit_saved::VARCHAR LIKE '%E%' THEN '✗ FAIL: Scientific notation detected'
            WHEN estimated_credit_saved BETWEEN 0 AND 1 THEN '✓ PASS: Clean decimal format'
            ELSE '⚠ CHECK MANUALLY'
        END AS format_check
    FROM T_EXECUTION_LOG
    ORDER BY created_at DESC
    LIMIT 1
)
SELECT 
    estimated_credit_saved,
    format_check
FROM latest_log;

-- ============================================================================
-- STEP 6: Test with larger dataset (simulated)
-- ============================================================================
SELECT 'Testing with simulated 100MB dataset...' AS status;

-- Create test table
CREATE OR REPLACE TABLE T_TEST_CREDITS (id INT, data VARCHAR(100));
INSERT INTO T_TEST_CREDITS VALUES (1, 'test');

-- Prime cache
CALL SP_ROUTE_QUERY('SELECT * FROM T_TEST_CREDITS', CURRENT_ROLE());

-- Simulate 100MB
UPDATE T_METADATA_CACHE
SET table_bytes = 104857600  -- 100 MB
WHERE table_name = 'T_TEST_CREDITS';

-- Route again
CALL SP_ROUTE_QUERY('SELECT * FROM T_TEST_CREDITS', CURRENT_ROLE());

-- Check result
SELECT 
    'Expected: 0.0200 credits (100MB * 0.0002)' AS expected,
    estimated_credit_saved AS actual,
    CASE 
        WHEN estimated_credit_saved BETWEEN 0.019 AND 0.021 THEN '✓ PASS'
        WHEN estimated_credit_saved::VARCHAR LIKE '%e%' THEN '✗ FAIL: Scientific notation'
        ELSE '⚠ CHECK VALUE'
    END AS status
FROM T_EXECUTION_LOG
ORDER BY created_at DESC
LIMIT 1;

-- ============================================================================
-- STEP 7: Check for any errors
-- ============================================================================
SELECT 'Checking for logging errors...' AS status;

SELECT 
    execution_id,
    status,
    fallback_reason,
    created_at
FROM T_EXECUTION_LOG
WHERE status = 'ERROR'
ORDER BY created_at DESC
LIMIT 5;

-- ============================================================================
-- FINAL SUMMARY
-- ============================================================================
SELECT '╔════════════════════════════════════════════════════════════════╗' AS banner;
SELECT '║  FINAL VERIFICATION                                            ║' AS banner;
SELECT '╚════════════════════════════════════════════════════════════════╝' AS banner;

WITH summary AS (
    SELECT 
        COUNT(*) AS total_logs,
        SUM(CASE WHEN status = 'SUCCESS' THEN 1 ELSE 0 END) AS successful_logs,
        SUM(CASE WHEN status = 'ERROR' THEN 1 ELSE 0 END) AS error_logs,
        SUM(CASE WHEN estimated_credit_saved::VARCHAR LIKE '%e%' OR estimated_credit_saved::VARCHAR LIKE '%E%' THEN 1 ELSE 0 END) AS scientific_notation_count
    FROM T_EXECUTION_LOG
    WHERE created_at > DATEADD(minute, -5, CURRENT_TIMESTAMP())
)
SELECT 
    CASE 
        WHEN total_logs = 0 THEN '✗ FAILED: No logs created'
        WHEN error_logs > 0 THEN '⚠ WARNING: Some logging errors occurred'
        WHEN scientific_notation_count > 0 THEN '⚠ WARNING: Scientific notation still present'
        WHEN successful_logs = total_logs THEN '✓ SUCCESS: All tests passed!'
        ELSE '⚠ PARTIAL SUCCESS'
    END AS overall_status,
    total_logs,
    successful_logs,
    error_logs,
    scientific_notation_count
FROM summary;

-- Cleanup
DROP TABLE IF EXISTS T_TEST_CREDITS;
