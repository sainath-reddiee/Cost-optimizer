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
        # Step 1: Validate user permissions
        # (In production, check if user has SELECT on target tables)
        # For v1, we assume permission check is done by Snowflake
        
        # Step 2: Hash query for PII protection
        query_hash = hashlib.sha256(query_sql.encode()).hexdigest()
        
        # Step 3: Analyze query structure
        analysis_result = session.call(
            'SP_ANALYZE_QUERY',
            query_sql
        )
        
        # Handle parse errors (conservative routing)
        if 'parse_error' in analysis_result:
            return create_routing_decision(
                session=session,
                execution_id=execution_id,
                request_id=request_id,
                user_role=user_role,
                query_hash=query_hash,
                target_engine='SNOWFLAKE',
                confidence=100,
                reason=f"Could not parse query: {analysis_result['parse_error']}",
                metadata=analysis_result,
                rule_results=[]
            )
        
        # Step 4: Collect metadata for tables in query
        metadata = session.call(
            'SP_GET_TABLE_STATS',
            analysis_result.get('tables', [])
        )
        
        # Merge analysis and metadata
        full_metadata = {**analysis_result, **metadata}
        
        # Step 5: Evaluate routing rules
        routing_decision = session.call(
            'SP_EVALUATE_ROUTING_RULES',
            full_metadata
        )
        
        # Step 6: Estimate credit savings if routed to DuckDB
        if routing_decision['target_engine'] == 'DUCKDB':
            estimated_credits = session.call(
                'UDF_ESTIMATE_CREDITS',
                full_metadata.get('total_dataset_size_mb', 0)
            )
            routing_decision['estimated_credit_saved'] = estimated_credits
        else:
            routing_decision['estimated_credit_saved'] = 0.0
        
        # Step 7: Log execution decision
        session.call(
            'SP_LOG_EXECUTION',
            execution_id,
            request_id,
            user_role,
            query_hash,
            routing_decision,
            full_metadata
        )
        
        # Step 8: Return routing decision
        return {
            'execution_id': execution_id,
            'request_id': request_id,
            'target_engine': routing_decision['target_engine'],
            'confidence': routing_decision['confidence'],
            'routing_reason': routing_decision['reason'],
            'estimated_credit_saved': routing_decision.get('estimated_credit_saved', 0.0),
            'fallback_plan': 'SNOWFLAKE',  # Always fallback to Snowflake
            'rule_evaluations': routing_decision.get('rule_evaluations', []),
            'metadata': {
                'dataset_size_mb': full_metadata.get('total_dataset_size_mb', 0),
                'table_count': len(full_metadata.get('tables', [])),
                'has_window_function': full_metadata.get('has_window_function', False),
                'has_large_join': full_metadata.get('has_large_join', False)
            }
        }
        
    except Exception as e:
        # On any error, fail safe to Snowflake
        error_msg = str(e)
        
        # Log error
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

# Entry point
return main(session, query_sql, user_role, request_id, execution_context)
$$;

COMMENT ON PROCEDURE SP_ROUTE_QUERY IS 
  'Main entry point for query routing. Returns routing decision with engine, confidence, and reasoning.';

-- Grant execute permission
GRANT USAGE ON PROCEDURE SP_ROUTE_QUERY(VARCHAR, VARCHAR, VARCHAR, OBJECT) TO ROLE IQR_USER_ROLE;
GRANT USAGE ON PROCEDURE SP_ROUTE_QUERY(VARCHAR, VARCHAR, VARCHAR, OBJECT) TO ROLE IQR_ADMIN_ROLE;
