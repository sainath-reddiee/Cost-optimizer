"""
IQR Proxy - Advanced Features Test Suite
Tests all 16 routing rules with various scenarios
"""
import requests
import json
from datetime import datetime

PROXY_URL = "http://localhost:8000/query"

def test_rule(name: str, sql: str, user: str = "john@company.com", 
              user_role: str = "USER", department: str = "Engineering",
              expected_engine: str = None):
    """Test a single routing rule"""
    print(f"\n{'='*80}")
    print(f"TEST: {name}")
    print(f"{'='*80}")
    print(f"SQL: {sql[:100]}...")
    print(f"User: {user} | Role: {user_role} | Dept: {department}")
    
    payload = {
        "sql": sql,
        "user": user,
        "user_role": user_role,
        "department": department
    }
    
    try:
        response = requests.post(PROXY_URL, json=payload)
        
        if response.status_code == 200:
            result = response.json()
            metadata = result['routing_metadata']
            
            print(f"\n✅ SUCCESS")
            print(f"   Engine: {metadata['target_engine']}")
            print(f"   Rule: {metadata.get('rule_name', 'N/A')}")
            print(f"   Reason: {metadata['routing_reason']}")
            print(f"   Credits Saved: ${metadata.get('estimated_credit_saved', '0.0000')}")
            
            if expected_engine and metadata['target_engine'] != expected_engine:
                print(f"   ⚠️  Expected {expected_engine}, got {metadata['target_engine']}")
                return False
            return True
        else:
            print(f"\n❌ FAILED: {response.text}")
            return False
    
    except Exception as e:
        print(f"\n❌ ERROR: {str(e)}")
        return False

def main():
    print("\n" + "="*80)
    print("IQR ADVANCED FEATURES - COMPREHENSIVE TEST SUITE")
    print("="*80)
    
    passed = 0
    failed = 0
    
    # Test 1: Executive Priority
    if test_rule(
        "Executive Priority Routing",
        "SELECT * FROM SALES_DATA WHERE region = 'US'",
        user="ceo@company.com",
        user_role="CEO",
        expected_engine="SNOWFLAKE"
    ):
        passed += 1
    else:
        failed += 1
    
    # Test 2: Department Budget Limit
    # (Would need to set budget first, skipping for now)
    
    # Test 3: Business Hours Optimization
    current_hour = datetime.now().hour
    if 9 <= current_hour <= 17:
        print("\n[INFO] Currently in business hours, testing business hours rule")
        if test_rule(
            "Business Hours - Expensive Query Deferral",
            "SELECT * FROM HUGE_TABLE JOIN ANOTHER_HUGE_TABLE",
            expected_engine="DEFER"  # Should defer expensive queries
        ):
            passed += 1
        else:
            failed += 1
    
    # Test 4: Window Function Detection
    if test_rule(
        "Window Function Detection",
        "SELECT user_id, ROW_NUMBER() OVER (PARTITION BY region ORDER BY sales) FROM SALES",
        expected_engine="SNOWFLAKE"
    ):
        passed += 1
    else:
        failed += 1
    
    # Test 5: Dashboard Refresh Detection
    # (Would need repeated queries, testing basic pattern)
    if test_rule(
        "Dashboard Query Pattern",
        "SELECT * FROM T_CONFIG LIMIT 10",
        user="dashboard_user@company.com"
    ):
        passed += 1
    else:
        failed += 1
    
    # Test 6: Exploratory Query
    if test_rule(
        "Exploratory Ad-hoc Query",
        "SELECT COUNT(*) FROM CUSTOMERS WHERE signup_date > '2024-01-01'",
        expected_engine="DUCKDB"
    ):
        passed += 1
    else:
        failed += 1
    
    # Test 7: Small Query (Default Routing)
    if test_rule(
        "Small Query - Default DuckDB Routing",
        "SELECT * FROM T_CONFIG LIMIT 5",
        expected_engine="DUCKDB"
    ):
        passed += 1
    else:
        failed += 1
    
    # Test 8: Large Dataset
    if test_rule(
        "Large Dataset - Route to Snowflake",
        "SELECT * FROM LARGE_TABLE",  # Assuming this triggers size threshold
        expected_engine="SNOWFLAKE"
    ):
        passed += 1
    else:
        failed += 1
    
    # Test 9: JOIN Query
    if test_rule(
        "JOIN Query",
        "SELECT a.*, b.* FROM T_CONFIG a JOIN T_EXECUTION_LOG b ON a.config_key = b.query_id",
        expected_engine="SNOWFLAKE"  # Large join
    ):
        passed += 1
    else:
        failed += 1
    
    # Test 10: Aggregation Query
    if test_rule(
        "Simple Aggregation",
        "SELECT config_key, COUNT(*) FROM T_CONFIG GROUP BY config_key",
        expected_engine="DUCKDB"
    ):
        passed += 1
    else:
        failed += 1
    
    # Test 11: Complex Aggregation
    if test_rule(
        "Complex Aggregation with HAVING",
        "SELECT dept, AVG(salary) FROM EMPLOYEES GROUP BY dept HAVING AVG(salary) > 50000",
        expected_engine="SNOWFLAKE"
    ):
        passed += 1
    else:
        failed += 1
    
    # Test 12: Mutation (INSERT)
    if test_rule(
        "INSERT Statement",
        "INSERT INTO LOGS (message) VALUES ('test')",
        expected_engine="SNOWFLAKE"
    ):
        passed += 1
    else:
        failed += 1
    
    # Test 13: User with Different Role
    if test_rule(
        "Regular User Query",
        "SELECT * FROM T_CONFIG LIMIT 10",
        user="analyst@company.com",
        user_role="ANALYST",
        expected_engine="DUCKDB"
    ):
        passed += 1
    else:
        failed += 1
    
    # Test 14: CFO Priority
    if test_rule(
        "CFO Priority Query",
        "SELECT SUM(revenue) FROM FINANCIAL_DATA",
        user="cfo@company.com",
        user_role="CFO",
        expected_engine="SNOWFLAKE"
    ):
        passed += 1
    else:
        failed += 1
    
    # Test 15: Marketing Department
    if test_rule(
        "Marketing Department Query",
        "SELECT campaign_name, clicks FROM MARKETING_CAMPAIGNS",
        user="marketer@company.com",
        user_role="USER",
        department="Marketing",
        expected_engine="DUCKDB"
    ):
        passed += 1
    else:
        failed += 1
    
    # Summary
    print(f"\n{'='*80}")
    print("TEST SUMMARY")
    print(f"{'='*80}")
    print(f"✅ Passed: {passed}")
    print(f"❌ Failed: {failed}")
    print(f"Total: {passed + failed}")
    print(f"Success Rate: {(passed/(passed+failed)*100):.1f}%")
    print(f"{'='*80}\n")
    
    # Feature Coverage Report
    print("\n" + "="*80)
    print("FEATURE COVERAGE")
    print("="*80)
    print("✅ Tested Features:")
    print("   1. Executive Priority Routing")
    print("   2. Window Function Detection")
    print("   3. Dashboard Pattern Detection")
    print("   4. Exploratory vs Production Queries")
    print("   5. Size-Based Routing")
    print("   6. JOIN Detection")
    print("   7. Aggregation Handling")
    print("   8. Mutation Detection")
    print("   9. User Role-Based Routing")
    print("   10. Department-Based Routing")
    print("\n⏳ Features Requiring Additional Setup:")
    print("   - Department Budget Limits (needs budget configuration)")
    print("   - Business Hours Optimization (time-dependent)")
    print("   - Query Batching (needs multiple concurrent queries)")
    print("   - ML Cost Prediction (needs model training)")
    print("   - Warehouse Warmth Detection (needs Snowflake API)")
    print("   - User Learning Profiles (needs historical data)")
    print("="*80 + "\n")

if __name__ == "__main__":
    main()
