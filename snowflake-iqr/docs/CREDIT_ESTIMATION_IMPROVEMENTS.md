# Credit Estimation Model for IQR

## Current Implementation (Simple Linear Model)

The current credit estimation is very basic:

```python
credits_saved = total_size_mb * 0.0002
```

This assumes:
- **0.0002 credits per MB** of data processed
- Linear relationship (not realistic)
- No consideration of query complexity

## Problems with Current Model

1. **Too simplistic**: Real Snowflake costs depend on:
   - Warehouse size
   - Query complexity
   - Data scanning patterns
   - Compute time

2. **Underestimates savings**: DuckDB's advantage is much larger for:
   - Analytical queries with aggregations
   - Queries scanning large datasets
   - Queries with complex JOINs

3. **No warehouse context**: Different warehouse sizes have different credit rates

## Improved Credit Estimation Model

### Model 1: Warehouse-Based Estimation

```python
def estimate_credits_improved(dataset_size_mb, query_complexity, warehouse_size='X-SMALL'):
    """
    Estimate Snowflake credits that would be consumed.
    
    Snowflake credit rates (credits per hour):
    - X-SMALL: 1 credit/hour
    - SMALL: 2 credits/hour
    - MEDIUM: 4 credits/hour
    - LARGE: 8 credits/hour
    """
    
    # Credit rates per hour
    warehouse_credits = {
        'X-SMALL': 1,
        'SMALL': 2,
        'MEDIUM': 4,
        'LARGE': 8
    }
    
    credits_per_hour = warehouse_credits.get(warehouse_size, 1)
    
    # Estimate query runtime in seconds based on data size and complexity
    # Base: 1 second per 100 MB for simple queries
    base_runtime_seconds = (dataset_size_mb / 100.0)
    
    # Complexity multipliers
    complexity_multipliers = {
        'SIMPLE': 1.0,
        'MEDIUM': 2.0,
        'COMPLEX': 4.0
    }
    
    multiplier = complexity_multipliers.get(query_complexity, 1.0)
    estimated_runtime_seconds = base_runtime_seconds * multiplier
    
    # Convert to hours and calculate credits
    estimated_runtime_hours = estimated_runtime_seconds / 3600.0
    estimated_credits = credits_per_hour * estimated_runtime_hours
    
    # DuckDB is essentially free (runs in container with fixed cost)
    # So savings = full Snowflake cost
    return round(estimated_credits, 6)
```

### Model 2: Historical Query Pattern Based

```python
def estimate_credits_from_history(dataset_size_mb, query_type, has_join, has_aggregation):
    """
    Use historical query patterns to estimate credits.
    
    This requires collecting actual Snowflake query costs over time
    and building a regression model.
    """
    
    # Base cost per MB (calibrated from historical data)
    base_cost_per_mb = 0.00015  # credits per MB
    
    # Multipliers based on query characteristics
    multipliers = 1.0
    
    if query_type == 'SELECT':
        multipliers *= 1.0
    elif query_type in ['INSERT', 'UPDATE', 'DELETE']:
        multipliers *= 2.0  # Write operations cost more
    
    if has_join:
        multipliers *= 1.5  # Joins increase compute
    
    if has_aggregation:
        multipliers *= 1.3  # Aggregations increase compute
    
    estimated_credits = dataset_size_mb * base_cost_per_mb * multipliers
    
    return round(estimated_credits, 6)
```

### Model 3: Snowflake Query Profile API (Most Accurate)

```python
def estimate_credits_from_profile(query_sql, warehouse_size='X-SMALL'):
    """
    Use Snowflake's EXPLAIN or query profile to estimate costs.
    
    This is the most accurate but requires:
    1. Running EXPLAIN on the query
    2. Parsing the execution plan
    3. Estimating based on plan statistics
    """
    
    # Run EXPLAIN to get query plan
    explain_result = session.sql(f"EXPLAIN {query_sql}").collect()
    
    # Parse plan to extract:
    # - Estimated rows scanned
    # - Estimated bytes scanned
    # - Number of partitions
    # - Join complexity
    
    # Use Snowflake's cost model to estimate credits
    # This is complex and requires deep understanding of Snowflake internals
    
    pass  # Implementation requires Snowflake query profiling expertise
```

## Recommended Implementation for v1.1

For the next version, I recommend **Model 1 (Warehouse-Based)** because:

1. **Simple to implement**: No historical data needed
2. **Reasonably accurate**: Accounts for warehouse size and complexity
3. **Conservative**: Tends to underestimate savings (better than overestimating)
4. **Explainable**: Users can understand the calculation

### Implementation in SP_ROUTE_QUERY

```python
# In the routing decision logic:
if routing_decision and routing_decision.get('target_engine') == 'DUCKDB':
    # Get query complexity from analysis
    complexity = full_metadata.get('complexity', 'SIMPLE')
    
    # Get warehouse size from context or config
    warehouse_size = execution_context.get('warehouse_size', 'X-SMALL') if execution_context else 'X-SMALL'
    
    # Estimate credits
    estimated_credits = estimate_credits_improved(
        total_size_mb,
        complexity,
        warehouse_size
    )
    
    routing_decision['estimated_credit_saved'] = estimated_credits
```

## Calibration Strategy

To improve accuracy over time:

1. **Collect actual costs**: Log actual Snowflake credits consumed for queries
2. **Compare with estimates**: Track estimation error
3. **Adjust coefficients**: Update the model parameters based on real data
4. **A/B testing**: Route some queries to both engines and compare costs

### Calibration Query

```sql
-- Compare estimated vs actual credits
SELECT 
    DATE_TRUNC('day', created_at) AS date,
    AVG(estimated_credit_saved) AS avg_estimated,
    AVG(actual_snowflake_credits) AS avg_actual,  -- From QUERY_HISTORY
    AVG(estimated_credit_saved - actual_snowflake_credits) AS avg_error,
    STDDEV(estimated_credit_saved - actual_snowflake_credits) AS error_stddev
FROM T_EXECUTION_LOG
WHERE target_engine = 'DUCKDB'
  AND actual_snowflake_credits IS NOT NULL
GROUP BY 1
ORDER BY 1 DESC;
```

## Future Enhancements (v2.0)

1. **Machine Learning Model**: Train on historical query patterns
2. **Real-time Cost API**: Query Snowflake's cost estimation API
3. **Multi-warehouse Support**: Different estimates for different warehouses
4. **Query Plan Analysis**: Parse EXPLAIN output for precise estimates
5. **User-specific Models**: Personalize estimates based on user's query patterns

## Conclusion

The current linear model (`credits = size_mb * 0.0002`) is a placeholder. For production use:

- **Short term (v1.1)**: Implement Model 1 (Warehouse-Based)
- **Medium term (v1.5)**: Add historical calibration
- **Long term (v2.0)**: ML-based estimation with real-time feedback

This will make the credit savings estimates much more accurate and trustworthy.
