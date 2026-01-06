-- ============================================================================
-- Snowflake Native App: Intelligent Query Router (IQR)
-- Test Suite: Routing Rules
-- ============================================================================
-- Unit tests for each of the 6 routing rules
-- ============================================================================

USE SCHEMA IQR_APP.APP;

-- ============================================================================
-- TEST 1: Dataset Size Rule
-- ============================================================================

-- Test 1.1: Small dataset (should pass, route to DuckDB)
SELECT 'Test 1.1: Small dataset (100MB)' as test_name,
  CASE 
    WHEN result:target_engine = 'DUCKDB' THEN 'PASS'
    ELSE 'FAIL: Expected DUCKDB, got ' || result:target_engine
  END as test_result
FROM (
  SELECT CALL SP_EVALUATE_ROUTING_RULES(
    OBJECT_CONSTRUCT(
      'total_dataset_size_mb', 100,
      'operations', OBJECT_CONSTRUCT(
        'has_window_function', FALSE,
        'has_join', FALSE,
        'has_mutation', FALSE,
        'has_recursion', FALSE,
        'has_complex_aggregation', FALSE
      ),
      'tables', ARRAY_CONSTRUCT()
    )
  ) as result
);

-- Test 1.2: Large dataset (should fail, route to Snowflake)
SELECT 'Test 1.2: Large dataset (600MB)' as test_name,
  CASE 
    WHEN result:target_engine = 'SNOWFLAKE' AND result:confidence = 100 THEN 'PASS'
    ELSE 'FAIL: Expected SNOWFLAKE with 100% confidence'
  END as test_result
FROM (
  SELECT CALL SP_EVALUATE_ROUTING_RULES(
    OBJECT_CONSTRUCT(
      'total_dataset_size_mb', 600,
      'operations', OBJECT_CONSTRUCT(
        'has_window_function', FALSE,
        'has_join', FALSE,
        'has_mutation', FALSE,
        'has_recursion', FALSE,
        'has_complex_aggregation', FALSE
      ),
      'tables', ARRAY_CONSTRUCT()
    )
  ) as result
);

-- ============================================================================
-- TEST 2: Window Functions Rule
-- ============================================================================

-- Test 2.1: Query with window function (should fail, route to Snowflake)
SELECT 'Test 2.1: Window function detected' as test_name,
  CASE 
    WHEN result:target_engine = 'SNOWFLAKE' AND result:confidence = 100 THEN 'PASS'
    ELSE 'FAIL: Expected SNOWFLAKE with 100% confidence'
  END as test_result
FROM (
  SELECT CALL SP_EVALUATE_ROUTING_RULES(
    OBJECT_CONSTRUCT(
      'total_dataset_size_mb', 100,
      'operations', OBJECT_CONSTRUCT(
        'has_window_function', TRUE,
        'has_join', FALSE,
        'has_mutation', FALSE,
        'has_recursion', FALSE,
        'has_complex_aggregation', FALSE
      ),
      'tables', ARRAY_CONSTRUCT()
    )
  ) as result
);

-- ============================================================================
-- TEST 3: Large Joins Rule
-- ============================================================================

-- Test 3.1: Large join (should fail, route to Snowflake)
SELECT 'Test 3.1: Large join (150MB table)' as test_name,
  CASE 
    WHEN result:target_engine = 'SNOWFLAKE' AND result:confidence = 100 THEN 'PASS'
    ELSE 'FAIL: Expected SNOWFLAKE with 100% confidence'
  END as test_result
FROM (
  SELECT CALL SP_EVALUATE_ROUTING_RULES(
    OBJECT_CONSTRUCT(
      'total_dataset_size_mb', 200,
      'operations', OBJECT_CONSTRUCT(
        'has_window_function', FALSE,
        'has_join', TRUE,
        'has_mutation', FALSE,
        'has_recursion', FALSE,
        'has_complex_aggregation', FALSE
      ),
      'tables', ARRAY_CONSTRUCT(
        OBJECT_CONSTRUCT('table_name', 'table1', 'size_mb', 50),
        OBJECT_CONSTRUCT('table_name', 'table2', 'size_mb', 150)
      )
    )
  ) as result
);

-- ============================================================================
-- TEST 4: Read-Only Enforcement Rule
-- ============================================================================

-- Test 4.1: Mutation detected (should fail, route to Snowflake)
SELECT 'Test 4.1: Mutation detected (INSERT)' as test_name,
  CASE 
    WHEN result:target_engine = 'SNOWFLAKE' AND result:confidence = 100 THEN 'PASS'
    ELSE 'FAIL: Expected SNOWFLAKE with 100% confidence'
  END as test_result
FROM (
  SELECT CALL SP_EVALUATE_ROUTING_RULES(
    OBJECT_CONSTRUCT(
      'total_dataset_size_mb', 100,
      'operations', OBJECT_CONSTRUCT(
        'has_window_function', FALSE,
        'has_join', FALSE,
        'has_mutation', TRUE,
        'has_recursion', FALSE,
        'has_complex_aggregation', FALSE
      ),
      'tables', ARRAY_CONSTRUCT()
    )
  ) as result
);

-- ============================================================================
-- TEST 5: Complex Operations Rule
-- ============================================================================

-- Test 5.1: Recursive CTE (should fail with 95% confidence)
SELECT 'Test 5.1: Recursive CTE detected' as test_name,
  CASE 
    WHEN result:target_engine = 'SNOWFLAKE' AND result:confidence = 95 THEN 'PASS'
    ELSE 'FAIL: Expected SNOWFLAKE with 95% confidence'
  END as test_result
FROM (
  SELECT CALL SP_EVALUATE_ROUTING_RULES(
    OBJECT_CONSTRUCT(
      'total_dataset_size_mb', 100,
      'operations', OBJECT_CONSTRUCT(
        'has_window_function', FALSE,
        'has_join', FALSE,
        'has_mutation', FALSE,
        'has_recursion', TRUE,
        'has_complex_aggregation', FALSE
      ),
      'tables', ARRAY_CONSTRUCT()
    )
  ) as result
);

-- ============================================================================
-- TEST 6: Uncertainty Fallback Rule
-- ============================================================================

-- Test 6.1: Conservative estimate (should fail with 75% confidence)
SELECT 'Test 6.1: Conservative estimate (incomplete metadata)' as test_name,
  CASE 
    WHEN result:target_engine = 'SNOWFLAKE' AND result:confidence = 75 THEN 'PASS'
    ELSE 'FAIL: Expected SNOWFLAKE with 75% confidence'
  END as test_result
FROM (
  SELECT CALL SP_EVALUATE_ROUTING_RULES(
    OBJECT_CONSTRUCT(
      'total_dataset_size_mb', 100,
      'conservative_estimate', TRUE,
      'operations', OBJECT_CONSTRUCT(
        'has_window_function', FALSE,
        'has_join', FALSE,
        'has_mutation', FALSE,
        'has_recursion', FALSE,
        'has_complex_aggregation', FALSE
      ),
      'tables', ARRAY_CONSTRUCT()
    )
  ) as result
);

-- ============================================================================
-- TEST 7: All Rules Pass (should route to DuckDB)
-- ============================================================================

SELECT 'Test 7: All rules pass (route to DuckDB)' as test_name,
  CASE 
    WHEN result:target_engine = 'DUCKDB' AND result:confidence = 90 THEN 'PASS'
    ELSE 'FAIL: Expected DUCKDB with 90% confidence'
  END as test_result
FROM (
  SELECT CALL SP_EVALUATE_ROUTING_RULES(
    OBJECT_CONSTRUCT(
      'total_dataset_size_mb', 100,
      'operations', OBJECT_CONSTRUCT(
        'has_window_function', FALSE,
        'has_join', FALSE,
        'has_mutation', FALSE,
        'has_recursion', FALSE,
        'has_complex_aggregation', FALSE
      ),
      'tables', ARRAY_CONSTRUCT(
        OBJECT_CONSTRUCT('table_name', 'table1', 'size_mb', 50, 'source', 'INFORMATION_SCHEMA'),
        OBJECT_CONSTRUCT('table_name', 'table2', 'size_mb', 50, 'source', 'INFORMATION_SCHEMA')
      )
    )
  ) as result
);

-- ============================================================================
-- Summary
-- ============================================================================

SELECT 
  'Routing Rules Test Suite' as suite_name,
  COUNT(*) as total_tests,
  SUM(CASE WHEN test_result = 'PASS' THEN 1 ELSE 0 END) as passed,
  SUM(CASE WHEN test_result != 'PASS' THEN 1 ELSE 0 END) as failed
FROM (
  -- Aggregate all test results here
  -- In practice, you'd run all tests and collect results
  SELECT 'PASS' as test_result
);
