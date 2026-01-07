"""
IQR Proxy - Comprehensive Test Suite
Tests various query scenarios to demonstrate cost savings
"""
import requests
import json
from typing import Dict, Any

PROXY_URL = "http://localhost:8000/query"

def run_test(name: str, sql: str, expected_engine: str = None):
    """Run a single test query"""
    print(f"\n{'='*70}")
    print(f"TEST: {name}")
    print(f"{'='*70}")
    print(f"SQL: {sql[:100]}..." if len(sql) > 100 else f"SQL: {sql}")
    
    try:
        response = requests.post(PROXY_URL, json={"sql": sql})
        
        if response.status_code == 200:
            result = response.json()
            metadata = result['routing_metadata']
            
            print(f"\n✅ SUCCESS")
            print(f"   Engine: {metadata['target_engine']}")
            print(f"   Reason: {metadata['routing_reason']}")
            print(f"   Credits Saved: ${metadata['estimated_credit_saved']}")
            print(f"   Rows: {result['row_count']}")
            print(f"   Dataset Size: {metadata.get('dataset_size_mb', 0):.2f} MB")
            
            if expected_engine and metadata['target_engine'] != expected_engine:
                print(f"   ⚠️  Expected {expected_engine}, got {metadata['target_engine']}")
            
            return metadata
        else:
            print(f"\n❌ FAILED: {response.text}")
            return None
    
    except Exception as e:
        print(f"\n❌ ERROR: {str(e)}")
        return None

def main():
    print("\n" + "="*70)
    print("IQR PROXY - COMPREHENSIVE TEST SUITE")
    print("="*70)
    
    total_credits_saved = 0.0
    test_results = []
    
    # Test 1: Small table query (should route to DuckDB)
    result = run_test(
        "Small Table - Simple SELECT",
        "SELECT * FROM IQR_APP.APP.T_CONFIG LIMIT 10",
        expected_engine="DUCKDB"
    )
    if result:
        test_results.append(result)
        total_credits_saved += float(result['estimated_credit_saved'])
    
    # Test 2: Aggregation on small table (should route to DuckDB)
    result = run_test(
        "Small Table - Aggregation",
        "SELECT config_key, COUNT(*) FROM IQR_APP.APP.T_CONFIG GROUP BY config_key",
        expected_engine="DUCKDB"
    )
    if result:
        test_results.append(result)
        total_credits_saved += float(result['estimated_credit_saved'])
    
    # Test 3: Filter query (should route to DuckDB)
    result = run_test(
        "Small Table - Filtered Query",
        "SELECT * FROM IQR_APP.APP.T_CONFIG WHERE config_key = 'DATASET_SIZE_THRESHOLD_MB'",
        expected_engine="DUCKDB"
    )
    if result:
        test_results.append(result)
        total_credits_saved += float(result['estimated_credit_saved'])
    
    # Test 4: Window function (should route to Snowflake)
    result = run_test(
        "Window Function - Should Route to Snowflake",
        "SELECT config_key, ROW_NUMBER() OVER (ORDER BY config_key) FROM IQR_APP.APP.T_CONFIG",
        expected_engine="SNOWFLAKE"
    )
    if result:
        test_results.append(result)
    
    # Test 5: Multiple tables (if available)
    result = run_test(
        "Multiple Tables - Join",
        """
        SELECT c.config_key, e.execution_id 
        FROM IQR_APP.APP.T_CONFIG c
        LEFT JOIN IQR_APP.APP.T_EXECUTION_LOG e ON 1=1
        LIMIT 5
        """,
        expected_engine="DUCKDB"  # Small tables
    )
    if result:
        test_results.append(result)
        total_credits_saved += float(result['estimated_credit_saved'])
    
    # Summary
    print(f"\n{'='*70}")
    print("SUMMARY")
    print(f"{'='*70}")
    print(f"Total Tests Run: {len(test_results)}")
    print(f"DuckDB Routed: {sum(1 for r in test_results if r['target_engine'] == 'DUCKDB')}")
    print(f"Snowflake Routed: {sum(1 for r in test_results if r['target_engine'] == 'SNOWFLAKE')}")
    print(f"\n💰 TOTAL CREDITS SAVED: ${total_credits_saved:.4f}")
    print(f"\nNote: Credits saved are estimates based on dataset size.")
    print(f"Actual savings depend on query complexity and warehouse size.")
    print(f"{'='*70}\n")

if __name__ == "__main__":
    main()
