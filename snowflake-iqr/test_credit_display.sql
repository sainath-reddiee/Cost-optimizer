-- ============================================================================
-- Better Credit Display Test
-- ============================================================================
-- This tests with larger datasets to show more meaningful credit savings
-- ============================================================================

USE ROLE IQR_ADMIN_ROLE;
USE SCHEMA IQR_APP.APP;

-- ============================================================================
-- Test with realistic data sizes
-- ============================================================================

-- Clear cache first
TRUNCATE TABLE T_METADATA_CACHE;

-- Create test table
CREATE OR REPLACE TABLE T_TEST_REALISTIC (id INT, data VARCHAR(100));
INSERT INTO T_TEST_REALISTIC VALUES (1, 'test');

-- Prime cache
CALL SP_ROUTE_QUERY('SELECT * FROM T_TEST_REALISTIC', CURRENT_ROLE());

-- ============================================================================
-- Scenario 1: 100 MB dataset (should show 0.02 credits)
-- ============================================================================
SELECT 'Test 1: 100 MB dataset' AS test;

UPDATE T_METADATA_CACHE
SET table_bytes = 104857600  -- 100 MB
WHERE table_name = 'T_TEST_REALISTIC';

CALL SP_ROUTE_QUERY('SELECT * FROM T_TEST_REALISTIC', CURRENT_ROLE());

-- Check result
SELECT 
    'Expected: 0.02 credits' AS expected,
    estimated_credit_saved AS actual,
    CASE 
        WHEN estimated_credit_saved BETWEEN 0.019 AND 0.021 THEN '✓ PASS'
        ELSE '✗ FAIL'
    END AS status
FROM T_EXECUTION_LOG
ORDER BY created_at DESC
LIMIT 1;

-- ============================================================================
-- Scenario 2: 250 MB dataset (should show 0.05 credits)
-- ============================================================================
SELECT 'Test 2: 250 MB dataset' AS test;

UPDATE T_METADATA_CACHE
SET table_bytes = 262144000  -- 250 MB
WHERE table_name = 'T_TEST_REALISTIC';

CALL SP_ROUTE_QUERY('SELECT * FROM T_TEST_REALISTIC', CURRENT_ROLE());

-- Check result
SELECT 
    'Expected: 0.05 credits' AS expected,
    estimated_credit_saved AS actual,
    CASE 
        WHEN estimated_credit_saved BETWEEN 0.049 AND 0.051 THEN '✓ PASS'
        ELSE '✗ FAIL'
    END AS status
FROM T_EXECUTION_LOG
ORDER BY created_at DESC
LIMIT 1;

-- ============================================================================
-- Summary: Show all recent routing decisions
-- ============================================================================
SELECT 
    created_at,
    target_engine,
    PARSE_JSON(metadata_snapshot):total_dataset_size_mb::FLOAT AS dataset_mb,
    estimated_credit_saved,
    routing_reason
FROM T_EXECUTION_LOG
ORDER BY created_at DESC
LIMIT 5;

-- Cleanup
DROP TABLE T_TEST_REALISTIC;
