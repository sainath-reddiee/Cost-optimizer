"""
IQR Proxy - Cost Savings Calculator
Estimates potential savings based on query patterns
"""
import requests

PROXY_URL = "http://localhost:8000/query"

def calculate_monthly_savings(queries_per_day: int, avg_query_size_mb: float, duckdb_percentage: float):
    """
    Calculate estimated monthly savings
    
    Args:
        queries_per_day: Number of queries executed per day
        avg_query_size_mb: Average dataset size per query in MB
        duckdb_percentage: Percentage of queries that can route to DuckDB (0-100)
    """
    # Snowflake pricing assumptions
    CREDITS_PER_HOUR_XSMALL = 1.0  # X-Small warehouse
    COST_PER_CREDIT = 2.00  # USD (varies by region/contract)
    MIN_WAREHOUSE_TIME_SECONDS = 60  # Minimum billing time
    
    # Calculate costs
    queries_per_month = queries_per_day * 30
    duckdb_queries = queries_per_month * (duckdb_percentage / 100)
    
    # Each query wakes warehouse for minimum 60 seconds
    # Assume average query takes 5 seconds, but billed for 60
    warehouse_hours_saved = (duckdb_queries * MIN_WAREHOUSE_TIME_SECONDS) / 3600
    credits_saved = warehouse_hours_saved * CREDITS_PER_HOUR_XSMALL
    cost_saved = credits_saved * COST_PER_CREDIT
    
    print("\n" + "="*70)
    print("MONTHLY COST SAVINGS ESTIMATE")
    print("="*70)
    print(f"\nAssumptions:")
    print(f"  • Queries per day: {queries_per_day:,}")
    print(f"  • Queries per month: {queries_per_month:,}")
    print(f"  • DuckDB routing rate: {duckdb_percentage}%")
    print(f"  • Warehouse: X-Small (1 credit/hour)")
    print(f"  • Cost per credit: ${COST_PER_CREDIT}")
    print(f"  • Min billing time: {MIN_WAREHOUSE_TIME_SECONDS}s")
    
    print(f"\nSavings:")
    print(f"  • Queries routed to DuckDB: {duckdb_queries:,.0f}")
    print(f"  • Warehouse hours saved: {warehouse_hours_saved:,.2f}")
    print(f"  • Credits saved: {credits_saved:,.2f}")
    print(f"  • 💰 Monthly cost savings: ${cost_saved:,.2f}")
    print(f"  • 💰 Annual cost savings: ${cost_saved * 12:,.2f}")
    print("="*70 + "\n")
    
    return cost_saved

def main():
    print("\n" + "="*70)
    print("IQR PROXY - COST SAVINGS CALCULATOR")
    print("="*70)
    
    # Scenario 1: Small BI dashboard (100 queries/day, 80% small queries)
    print("\n📊 SCENARIO 1: Small BI Dashboard")
    calculate_monthly_savings(
        queries_per_day=100,
        avg_query_size_mb=10,
        duckdb_percentage=80
    )
    
    # Scenario 2: Medium analytics workload (500 queries/day, 60% small queries)
    print("\n📊 SCENARIO 2: Medium Analytics Workload")
    calculate_monthly_savings(
        queries_per_day=500,
        avg_query_size_mb=50,
        duckdb_percentage=60
    )
    
    # Scenario 3: Large data exploration (1000 queries/day, 70% small queries)
    print("\n📊 SCENARIO 3: Large Data Exploration")
    calculate_monthly_savings(
        queries_per_day=1000,
        avg_query_size_mb=20,
        duckdb_percentage=70
    )
    
    # Scenario 4: Heavy BI usage (2000 queries/day, 50% small queries)
    print("\n📊 SCENARIO 4: Heavy BI Usage")
    calculate_monthly_savings(
        queries_per_day=2000,
        avg_query_size_mb=30,
        duckdb_percentage=50
    )
    
    print("\n💡 KEY INSIGHTS:")
    print("  • Even with conservative routing (50-60%), savings are significant")
    print("  • Savings scale linearly with query volume")
    print("  • Larger warehouses = even more savings (Medium = 2x, Large = 4x)")
    print("  • No infrastructure costs - runs in Snowpark Container Services")
    print("\n")

if __name__ == "__main__":
    main()
