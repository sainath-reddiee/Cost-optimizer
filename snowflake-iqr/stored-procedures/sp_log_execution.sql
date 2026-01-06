-- ============================================================================
-- Snowflake Native App: Intelligent Query Router (IQR)
-- Stored Procedure: SP_LOG_EXECUTION
-- ============================================================================
-- Logs execution details to T_EXECUTION_LOG with PII protection
-- ============================================================================

CREATE OR REPLACE PROCEDURE SP_LOG_EXECUTION(
  execution_id VARCHAR,
  request_id VARCHAR,
  user_role VARCHAR,
  query_hash VARCHAR,
  routing_decision OBJECT,
  metadata OBJECT
)
RETURNS BOOLEAN
LANGUAGE PYTHON
RUNTIME_VERSION = '3.9'
PACKAGES = ('snowflake-snowpark-python==1.13.0')
EXECUTE AS OWNER
AS
$$
import snowflake.snowpark as snowpark
from datetime import datetime
import json

def main(session: snowpark.Session, execution_id: str, request_id: str,
         user_role: str, query_hash: str, routing_decision: dict, 
         metadata: dict) -> bool:
    """
    Log execution to T_EXECUTION_LOG.
    
    Args:
        session: Snowpark session
        execution_id: Unique execution ID
        request_id: Request correlation ID
        user_role: User's role
        query_hash: SHA256 hash of query (PII protection)
        routing_decision: Routing decision object
        metadata: Query metadata
    
    Returns:
        bool: True if logged successfully
    """
    
    try:
        # Extract values from routing decision
        target_engine = routing_decision.get('target_engine', 'SNOWFLAKE')
        confidence = routing_decision.get('confidence', 100)
        reason = routing_decision.get('reason', 'Unknown')
        status = routing_decision.get('status', 'PENDING')
        
        # Extract metadata
        tables = metadata.get('tables', [])
        table_names = [t.get('table_name', '') for t in tables]
        dataset_size_mb = metadata.get('total_dataset_size_mb', 0)
        
        operations = metadata.get('operations', {})
        has_window = operations.get('has_window_function', False)
        has_join = operations.get('has_join', False)
        has_mutation = operations.get('has_mutation', False)
        has_recursion = operations.get('has_recursion', False)
        has_complex_agg = operations.get('has_complex_aggregation', False)
        
        # Extract rule evaluations
        rule_evals = routing_decision.get('rule_evaluations', [])
        rule_1_passed = get_rule_passed(rule_evals, 1)
        rule_2_passed = get_rule_passed(rule_evals, 2)
        rule_3_passed = get_rule_passed(rule_evals, 3)
        rule_4_passed = get_rule_passed(rule_evals, 4)
        rule_5_passed = get_rule_passed(rule_evals, 5)
        rule_6_passed = get_rule_passed(rule_evals, 6)
        
        # Metadata collection metrics
        metadata_time_ms = metadata.get('metadata_collection_time_ms', 0)
        metadata_cache_hit = metadata.get('metadata_cache_hit', False)
        
        # Build INSERT statement
        insert_sql = f"""
            INSERT INTO IQR_APP.APP.T_EXECUTION_LOG (
                execution_id,
                request_id,
                user_role,
                target_engine,
                routing_confidence,
                routing_reason,
                query_hash,
                query_tables,
                dataset_size_mb,
                has_window_function,
                has_large_join,
                has_mutation,
                has_recursion,
                has_complex_aggregation,
                status,
                rule_1_dataset_size_passed,
                rule_2_no_window_passed,
                rule_3_no_large_join_passed,
                rule_4_read_only_passed,
                rule_5_simple_ops_passed,
                rule_6_complete_metadata_passed,
                metadata_collection_time_ms,
                metadata_cache_hit,
                created_at
            ) VALUES (
                '{execution_id}',
                '{request_id}',
                '{user_role}',
                '{target_engine}',
                {confidence},
                '{escape_sql(reason)}',
                '{query_hash}',
                PARSE_JSON('{json.dumps(table_names)}'),
                {dataset_size_mb},
                {has_window},
                {has_join},
                {has_mutation},
                {has_recursion},
                {has_complex_agg},
                '{status}',
                {rule_1_passed if rule_1_passed is not None else 'NULL'},
                {rule_2_passed if rule_2_passed is not None else 'NULL'},
                {rule_3_passed if rule_3_passed is not None else 'NULL'},
                {rule_4_passed if rule_4_passed is not None else 'NULL'},
                {rule_5_passed if rule_5_passed is not None else 'NULL'},
                {rule_6_passed if rule_6_passed is not None else 'NULL'},
                {metadata_time_ms},
                {metadata_cache_hit},
                CURRENT_TIMESTAMP()
            )
        """
        
        # Execute insert
        session.sql(insert_sql).collect()
        
        return True
        
    except Exception as e:
        # If logging fails, don't fail the query
        # Just log error to system (in production, send to monitoring)
        print(f"Error logging execution: {str(e)}")
        return False

def get_rule_passed(rule_evals: list, rule_id: int):
    """Extract whether a specific rule passed."""
    for rule in rule_evals:
        if rule.get('rule_id') == rule_id:
            return rule.get('passed')
    return None

def escape_sql(text: str) -> str:
    """Escape single quotes for SQL."""
    return text.replace("'", "''")

# Entry point
return main(session, execution_id, request_id, user_role, query_hash, 
           routing_decision, metadata)
$$;

COMMENT ON PROCEDURE SP_LOG_EXECUTION IS 
  'Logs execution details to T_EXECUTION_LOG with PII protection (query hashing).';

-- Grant execute permission
GRANT USAGE ON PROCEDURE SP_LOG_EXECUTION(VARCHAR, VARCHAR, VARCHAR, VARCHAR, OBJECT, OBJECT) 
  TO ROLE IQR_USER_ROLE;
GRANT USAGE ON PROCEDURE SP_LOG_EXECUTION(VARCHAR, VARCHAR, VARCHAR, VARCHAR, OBJECT, OBJECT) 
  TO ROLE IQR_ADMIN_ROLE;
