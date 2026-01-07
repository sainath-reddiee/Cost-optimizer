-- ============================================================================
-- DEBUG VERSION: SP_ROUTE_QUERY with Error Visibility
-- ============================================================================
-- This version will THROW errors instead of catching them
-- so we can see exactly what's failing in the logging
-- ============================================================================

USE ROLE IQR_ADMIN_ROLE;
USE SCHEMA IQR_APP.APP;

-- First, let's test if we can insert into T_EXECUTION_LOG manually
SELECT 'Testing manual INSERT into T_EXECUTION_LOG...' AS status;

-- Test 1: Minimal INSERT with only required fields
BEGIN;
    INSERT INTO T_EXECUTION_LOG (
        execution_id,
        request_id,
        user_role,
        query_hash,
        target_engine,
        routing_confidence,
        routing_reason,
        status
    ) VALUES (
        'test-exec-001',
        'test-req-001',
        CURRENT_ROLE(),
        'test-hash-123',
        'DUCKDB',
        90,
        'Test insert',
        'SUCCESS'
    );
    
    SELECT 'Manual INSERT succeeded!' AS result;
    SELECT * FROM T_EXECUTION_LOG WHERE execution_id = 'test-exec-001';
ROLLBACK;

-- Test 2: Check if the table exists and what columns it has
SELECT 'Checking T_EXECUTION_LOG schema...' AS status;

SELECT 
    column_name,
    data_type,
    is_nullable
FROM IQR_APP.INFORMATION_SCHEMA.COLUMNS
WHERE table_schema = 'APP'
  AND table_name = 'T_EXECUTION_LOG'
ORDER BY ordinal_position;

-- Test 3: Try calling SP_ROUTE_QUERY and catch the error
SELECT 'Calling SP_ROUTE_QUERY...' AS status;

BEGIN
    CALL SP_ROUTE_QUERY('SELECT 1', CURRENT_ROLE());
EXCEPTION
    WHEN OTHER THEN
        SELECT 
            'ERROR CAUGHT!' AS status,
            :SQLCODE AS error_code,
            :SQLERRM AS error_message,
            :SQLSTATE AS sql_state;
END;

-- Test 4: Check if any data was inserted despite the error
SELECT 'Checking for any execution log entries...' AS status;
SELECT COUNT(*) AS total_rows FROM T_EXECUTION_LOG;
SELECT * FROM T_EXECUTION_LOG ORDER BY created_at DESC LIMIT 5;

-- Test 5: Check T_ROUTING_DECISIONS too
SELECT 'Checking T_ROUTING_DECISIONS...' AS status;
SELECT COUNT(*) AS total_rows FROM T_ROUTING_DECISIONS;
SELECT * FROM T_ROUTING_DECISIONS ORDER BY decided_at DESC LIMIT 5;
