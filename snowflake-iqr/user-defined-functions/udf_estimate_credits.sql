-- ============================================================================
-- Snowflake Native App: Intelligent Query Router (IQR)
-- User-Defined Function: UDF_ESTIMATE_CREDITS
-- ============================================================================
-- Estimates Snowflake credit cost based on dataset size
-- Uses simplified model for v1 (will be refined based on actual usage)
-- ============================================================================

CREATE OR REPLACE FUNCTION UDF_ESTIMATE_CREDITS(dataset_size_mb FLOAT)
RETURNS FLOAT
LANGUAGE PYTHON
RUNTIME_VERSION = '3.9'
AS
$$
def estimate_credits(dataset_size_mb: float) -> float:
    """
    Estimate Snowflake credits for a query based on dataset size.
    
    This is a simplified model for v1. Actual credit usage depends on:
    - Warehouse size
    - Query complexity
    - Data clustering
    - Cache hits
    
    Args:
        dataset_size_mb: Total dataset size in MB
    
    Returns:
        float: Estimated credits saved by using DuckDB instead of Snowflake
    """
    
    if dataset_size_mb <= 0:
        return 0.0
    
    # Simplified model:
    # - Small warehouse (X-Small): ~0.0003 credits per second
    # - Assume query runtime scales with dataset size
    # - DuckDB cost is negligible (~0.1x of Snowflake)
    
    # Estimate Snowflake runtime (seconds)
    # Rough heuristic: 1 MB = 0.01 seconds on X-Small warehouse
    estimated_runtime_seconds = dataset_size_mb * 0.01
    
    # Cap at reasonable maximum (5 minutes = 300 seconds)
    estimated_runtime_seconds = min(estimated_runtime_seconds, 300)
    
    # Estimate Snowflake credits
    # X-Small warehouse: 0.0003 credits/second
    credits_per_second = 0.0003
    snowflake_credits = estimated_runtime_seconds * credits_per_second
    
    # DuckDB cost is negligible (assume 10% of Snowflake)
    duckdb_credits = snowflake_credits * 0.1
    
    # Credits saved
    credits_saved = snowflake_credits - duckdb_credits
    
    # Round to 4 decimal places
    return round(credits_saved, 4)

# Entry point
return estimate_credits(dataset_size_mb)
$$;

COMMENT ON FUNCTION UDF_ESTIMATE_CREDITS IS 
  'Estimates Snowflake credits saved by routing to DuckDB based on dataset size.';

-- Grant execute permission
GRANT USAGE ON FUNCTION UDF_ESTIMATE_CREDITS(FLOAT) TO ROLE IQR_USER_ROLE;
GRANT USAGE ON FUNCTION UDF_ESTIMATE_CREDITS(FLOAT) TO ROLE IQR_ADMIN_ROLE;
