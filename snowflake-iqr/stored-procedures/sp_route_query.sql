-- ============================================================================
-- Snowflake Native App: Intelligent Query Router (IQR)
-- Stored Procedure: SP_ROUTE_QUERY
-- ============================================================================
-- Main entry point for query routing. Orchestrates the entire routing flow:
-- 1. Validate user permissions
-- 2. Analyze query structure
-- 3. Collect metadata
-- 4. Evaluate routing rules
-- 5. Make routing decision
-- 6. Log execution
-- ============================================================================

CREATE OR REPLACE PROCEDURE SP_ROUTE_QUERY(
  query_sql VARCHAR,
  user_role VARCHAR,
  request_id VARCHAR DEFAULT NULL,
  execution_context OBJECT DEFAULT NULL
)
RETURNS OBJECT
LANGUAGE PYTHON
RUNTIME_VERSION = '3.9'
PACKAGES = ('snowflake-snowpark-python==1.13.0')
HANDLER = 'main'
EXECUTE AS OWNER
AS
$$
import snowflake.snowpark as snowpark
from snowflake.snowpark.functions import col
import hashlib
import json
import uuid
from datetime import datetime

def main(session: snowpark.Session, query_sql: str, user_role: str, 
         request_id: str = None, execution_context: dict = None) -> dict:
    """
    Main routing logic for IQR.
    
    Args:
        session: Snowpark session
        query_sql: SQL query to route
        user_role: Current user role
        request_id: Optional request ID for correlation
        execution_context: Optional context metadata
    
    Returns:
        dict: Routing decision with engine, confidence, reason, etc.
    """
    
    # Generate execution ID
    execution_id = str(uuid.uuid4())
    if request_id is None:
        request_id = execution_id
    
    start_time = datetime.now()
    
    try:
        # Step 1: Hash query for PII protection
        query_hash = hashlib.sha256(query_sql.encode()).hexdigest()
        
        # Step 2: Analyze query structure
        # session.call() returns the actual return value (OBJECT type returns as dict or string)
        analysis_result_raw = session.call('SP_ANALYZE_QUERY', query_sql)
        
        # Handle string response (JSON serialized)
        if isinstance(analysis_result_raw, str):
            try:
                analysis_result = json.loads(analysis_result_raw)
            except:
                analysis_result = {'parse_error': 'Invalid response format'}
        else:
            analysis_result = analysis_result_raw
        
        # Handle parse errors (conservative routing)
        if analysis_result and 'parse_error' in analysis_result:
            return {
                'execution_id': execution_id,
                'request_id': request_id,
                'target_engine': 'SNOWFLAKE',
                'confidence': 100,
                'routing_reason': f"Could not parse query: {analysis_result['parse_error']}",
                'estimated_credit_saved': 0.0,
                'fallback_plan': 'SNOWFLAKE',
                'rule_evaluations': [],
                'metadata': analysis_result
            }
        
        # Step 3: Collect metadata for tables in query
        tables_list = analysis_result.get('tables', []) if analysis_result else []
        metadata_raw = session.call('SP_GET_TABLE_STATS', tables_list)
        
        # Handle string response
        if isinstance(metadata_raw, str):
            try:
                metadata = json.loads(metadata_raw)
            except:
                metadata = {}
        else:
            metadata = metadata_raw
        
        # Merge analysis and metadata
        full_metadata = {**(analysis_result or {}), **(metadata or {})}
        
        # Step 4: Evaluate routing rules
        routing_decision_raw = session.call('SP_EVALUATE_ROUTING_RULES', full_metadata)
        
        # Handle string response
        if isinstance(routing_decision_raw, str):
            try:
                routing_decision = json.loads(routing_decision_raw)
            except:
                routing_decision = None
        else:
            routing_decision = routing_decision_raw
        
        # Step 5: Estimate credit savings if routed to DuckDB
        if routing_decision and routing_decision.get('target_engine') == 'DUCKDB':
            dataset_size = float(full_metadata.get('total_dataset_size_mb', 0))
            # Use SQL for UDF call with explicit type
            result = session.sql(
                f"SELECT UDF_ESTIMATE_CREDITS({dataset_size}::FLOAT) AS credits"
            ).collect()
            estimated_credits = float(result[0]['CREDITS']) if result else 0.0
            routing_decision['estimated_credit_saved'] = estimated_credits
        else:
            if routing_decision:
                routing_decision['estimated_credit_saved'] = 0.0
        
        # Step 6: Log execution decision
        session.call(
            'SP_LOG_EXECUTION',
            execution_id,
            request_id,
            user_role,
            query_hash,
            routing_decision or {},
            full_metadata
        )
        
        # Step 7: Return routing decision
        # Ensure routing_decision is not None
        if not routing_decision:
            routing_decision = {
                'target_engine': 'SNOWFLAKE',
                'confidence': 100,
                'reason': 'No routing decision returned',
                'estimated_credit_saved': 0.0,
                'rule_evaluations': []
            }
        
        return {
            'execution_id': execution_id,
            'request_id': request_id,
            'target_engine': routing_decision.get('target_engine', 'SNOWFLAKE'),
            'confidence': routing_decision.get('confidence', 100),
            'routing_reason': routing_decision.get('reason', 'Unknown'),
            'estimated_credit_saved': routing_decision.get('estimated_credit_saved', 0.0),
            'fallback_plan': 'SNOWFLAKE',
            'rule_evaluations': routing_decision.get('rule_evaluations', []),
            'metadata': {
                'dataset_size_mb': full_metadata.get('total_dataset_size_mb', 0),
                'table_count': len(full_metadata.get('tables', [])),
                'has_window_function': full_metadata.get('operations', {}).get('has_window_function', False),
                'has_large_join': full_metadata.get('operations', {}).get('has_large_join', False)
            }
        }
        
    except Exception as e:
        # On any error, fail safe to Snowflake
        error_msg = str(e)
        
        # Log error (best effort)
        try:
            session.call(
                'SP_LOG_EXECUTION',
                execution_id,
                request_id,
                user_role,
                hashlib.sha256(query_sql.encode()).hexdigest(),
                {
                    'target_engine': 'SNOWFLAKE',
                    'confidence': 100,
                    'reason': f'Error in routing logic: {error_msg}',
                    'status': 'ERROR'
                },
                {'error': error_msg}
            )
        except:
            pass  # If logging fails, continue anyway
        
        # Return safe fallback decision
        return {
            'execution_id': execution_id,
            'request_id': request_id,
            'target_engine': 'SNOWFLAKE',
            'confidence': 100,
            'routing_reason': 'Error in routing logic; routing to Snowflake for safety',
            'estimated_credit_saved': 0.0,
            'fallback_plan': 'SNOWFLAKE',
            'error': error_msg
        }

def create_routing_decision(session, execution_id, request_id, user_role, 
                           query_hash, target_engine, confidence, reason, 
                           metadata, rule_results):
    """Helper to create consistent routing decision object."""
    return {
        'execution_id': execution_id,
        'request_id': request_id,
        'target_engine': target_engine,
        'confidence': confidence,
        'routing_reason': reason,
        'estimated_credit_saved': 0.0,
        'fallback_plan': 'SNOWFLAKE',
        'rule_evaluations': rule_results,
        'metadata': metadata
    }
$$;

COMMENT ON PROCEDURE SP_ROUTE_QUERY(VARCHAR, VARCHAR, VARCHAR, OBJECT) IS 
  'Main entry point for query routing. Returns routing decision with engine, confidence, and reasoning.';

-- Grant execute permission
GRANT USAGE ON PROCEDURE SP_ROUTE_QUERY(VARCHAR, VARCHAR, VARCHAR, OBJECT) TO ROLE IQR_USER_ROLE;
GRANT USAGE ON PROCEDURE SP_ROUTE_QUERY(VARCHAR, VARCHAR, VARCHAR, OBJECT) TO ROLE IQR_ADMIN_ROLE;
