-- ============================================================================
-- IQR ROUTING ENGINE VALIDATION TEST
-- ============================================================================
-- This script validates the routing logic by creating test tables and 
-- simulating different data sizes in the metadata cache.
-- ============================================================================

USE ROLE IQR_ADMIN_ROLE;
USE SCHEMA IQR_APP.APP;

-- ============================================================================
-- STEP 1: Create Test Tables
-- ============================================================================
SELECT 'Creating test tables...' AS status;

-- 1. Small Table (Real size: tiny)
CREATE OR REPLACE TABLE T_TEST_SMALL (
    id INT, 
    data VARCHAR(100)
);
INSERT INTO T_TEST_SMALL VALUES (1, 'Small data row 1'), (2, 'Small data row 2');

-- 2. Large Table (Real size: tiny, but we'll fake the metadata)
CREATE OR REPLACE TABLE T_TEST_LARGE (
    id INT, 
    data VARCHAR(100)
);
INSERT INTO T_TEST_LARGE VALUES (1, 'Large data row 1'), (2, 'Large data row 2');

-- 3. Complex Table (For join testing)
CREATE OR REPLACE TABLE T_TEST_COMPLEX (
    id INT, 
    details VARCHAR(100)
);
INSERT INTO T_TEST_COMPLEX VALUES (1, 'Detail 1'), (2, 'Detail 2');


-- ============================================================================
-- STEP 2: Prime the Cache (Initial Route)
-- ============================================================================
SELECT 'Priming cache with initial routes...' AS status;

-- Route once to populate cache with real (small) values
CALL SP_ROUTE_QUERY('SELECT * FROM T_TEST_SMALL', CURRENT_ROLE());
CALL SP_ROUTE_QUERY('SELECT * FROM T_TEST_LARGE', CURRENT_ROLE());
CALL SP_ROUTE_QUERY('SELECT * FROM T_TEST_COMPLEX', CURRENT_ROLE());


-- ============================================================================
-- STEP 3: Manipulate Cache to Simulate Scenarios
-- ============================================================================
SELECT 'Simulating data sizes in cache...' AS status;

-- Scenario 1: T_TEST_SMALL is 10 MB (Should route to DuckDB)
-- 10 MB = 10 * 1024 * 1024 = 10485760 bytes
UPDATE T_METADATA_CACHE
SET table_bytes = 10485760, row_count = 1000
WHERE table_name = 'T_TEST_SMALL';

-- Scenario 2: T_TEST_LARGE is 600 MB (Should route to Snowflake > 500MB limit)
-- 600 MB = 600 * 1024 * 1024 = 629145600 bytes
UPDATE T_METADATA_CACHE
SET table_bytes = 629145600, row_count = 1000000
WHERE table_name = 'T_TEST_LARGE';


-- ============================================================================
-- STEP 4: Run Validation Tests
-- ============================================================================
SELECT 'Running validation tests...' AS status;

-- TEST A: Routes to DuckDB (Small Data)
SELECT 'TEST A: Small Table (10MB) -> Expect DUCKDB' AS test_case;
CALL SP_ROUTE_QUERY('SELECT * FROM T_TEST_SMALL', CURRENT_ROLE());

-- TEST B: Routes to Snowflake (Large Data)
SELECT 'TEST B: Large Table (600MB) -> Expect SNOWFLAKE' AS test_case;
CALL SP_ROUTE_QUERY('SELECT * FROM T_TEST_LARGE', CURRENT_ROLE());

-- TEST C: Routes to Snowflake (Window Function)
SELECT 'TEST C: Window Function -> Expect SNOWFLAKE' AS test_case;
CALL SP_ROUTE_QUERY('SELECT id, RANK() OVER (ORDER BY id) FROM T_TEST_SMALL', CURRENT_ROLE());

-- TEST D: Routes to Snowflake (Write Operation)
SELECT 'TEST D: Write Operation -> Expect SNOWFLAKE' AS test_case;
CALL SP_ROUTE_QUERY('INSERT INTO T_TEST_SMALL VALUES (3, ''New Row'')', CURRENT_ROLE());


-- ============================================================================
-- STEP 5: Verify Results
-- ============================================================================
SELECT 'Verifying results...' AS status;

SELECT 
    execution_id,
    created_at,
    target_engine,
    routing_reason,
    PARSE_JSON(metadata_snapshot):total_dataset_size_mb::FLOAT AS estimated_size_mb,
    CASE 
        WHEN routing_reason LIKE '%T_TEST_SMALL%' AND target_engine = 'DUCKDB' THEN 'PASS'
        WHEN routing_reason LIKE '%T_TEST_LARGE%' AND target_engine = 'SNOWFLAKE' THEN 'PASS'
        WHEN routing_reason LIKE '%Window functions%' AND target_engine = 'SNOWFLAKE' THEN 'PASS'
        WHEN routing_reason LIKE '%Write operation%' AND target_engine = 'SNOWFLAKE' THEN 'PASS'
        ELSE 'CHECK MANUALLY' 
    END AS test_status
FROM T_EXECUTION_LOG
ORDER BY created_at DESC
LIMIT 4;

-- ============================================================================
-- Cleanup
-- ============================================================================
-- Uncomment to clean up
-- DROP TABLE T_TEST_SMALL;
-- DROP TABLE T_TEST_LARGE;
-- DROP TABLE T_TEST_COMPLEX;
