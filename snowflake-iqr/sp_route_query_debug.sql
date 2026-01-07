-- ============================================================================
-- DEBUG VERSION: SP_ROUTE_QUERY_DEBUG
-- ============================================================================
-- This version does NOT catch logging errors - it will fail loudly
-- so we can see what's wrong
-- ============================================================================

CREATE OR REPLACE PROCEDURE SP_ROUTE_QUERY_DEBUG(
  query_sql VARCHAR,
  user_role VARCHAR,
  request_id VARCHAR DEFAULT NULL,
  execution_context OBJECT DEFAULT NULL
)
RETURNS OBJECT
LANGUAGE PYTHON
RUNTIME_VERSION = '3.9'
PACKAGES = ('snowflake-snowpark-python==1.13.0', 'sqlparse==0.4.4')
HANDLER = 'main'
EXECUTE AS OWNER
AS
$$
import snowflake.snowpark as snowpark
import json
import uuid
import hashlib
from datetime import datetime

def main(session: snowpark.Session, query_sql: str, user_role: str, 
         request_id: str = None, execution_context: dict = None) -> dict:
    
    execution_id = str(uuid.uuid4())
    if request_id is None:
        request_id = execution_id
    
    query_hash = hashlib.sha256(query_sql.encode()).hexdigest()
    
    # Simple decision for testing
    decision = {
        'target_engine': 'DUCKDB',
        'confidence': 90,
        'routing_reason': 'Debug test',
        'estimated_credit_saved': '0.0020',
        'fallback_plan': 'SNOWFLAKE',
        'rule_evaluations': []
    }
    
    total_size_mb = 10.0
    full_metadata = {'test': 'data'}
    
    # Try to log - NO ERROR CATCHING
    print(f"Attempting to insert execution_id: {execution_id}")
    
    # Convert credit string to float
    credit_value = float(decision['estimated_credit_saved'])
    
    # Escape strings
    routing_reason_safe = decision['routing_reason'].replace("'", "''")
    
    log_sql = f"""
        INSERT INTO IQR_APP.APP.T_EXECUTION_LOG (
            execution_id, request_id, user_role, query_hash,
            target_engine, routing_confidence, routing_reason,
            estimated_credit_saved, fallback_plan, status,
            dataset_size_mb
        ) VALUES (
            '{execution_id}', '{request_id}', '{user_role}', '{query_hash}',
            '{decision['target_engine']}', {decision['confidence']}, '{routing_reason_safe}',
            {credit_value}, '{decision['fallback_plan']}', 'SUCCESS',
            {total_size_mb}
        )
    """
    
    print("SQL to execute:")
    print(log_sql)
    
    # Execute WITHOUT try/catch - let it fail if there's an error
    result = session.sql(log_sql).collect()
    print(f"Insert result: {result}")
    
    # Try routing decisions table too
    decision_id = str(uuid.uuid4())
    rule_evals_json = json.dumps(decision.get('rule_evaluations', [])).replace("'", "''")
    metadata_json = json.dumps(full_metadata).replace("'", "''")
    
    decision_sql = f"""
        INSERT INTO IQR_APP.APP.T_ROUTING_DECISIONS (
            decision_id, execution_id, query_hash,
            dataset_size_mb, query_complexity,
            rule_evaluations, target_engine, confidence, reason,
            metadata_snapshot
        ) VALUES (
            '{decision_id}', '{execution_id}', '{query_hash}',
            {total_size_mb}, 'SIMPLE',
            PARSE_JSON('{rule_evals_json}'),
            '{decision['target_engine']}', {decision['confidence']}, '{routing_reason_safe}',
            PARSE_JSON('{metadata_json}')
        )
    """
    
    print("Decision SQL to execute:")
    print(decision_sql)
    
    result2 = session.sql(decision_sql).collect()
    print(f"Decision insert result: {result2}")
    
    decision['execution_id'] = execution_id
    decision['request_id'] = request_id
    return decision

$$;

-- Grant permissions
GRANT USAGE ON PROCEDURE SP_ROUTE_QUERY_DEBUG(VARCHAR, VARCHAR, VARCHAR, OBJECT) TO ROLE IQR_USER_ROLE;
GRANT USAGE ON PROCEDURE SP_ROUTE_QUERY_DEBUG(VARCHAR, VARCHAR, VARCHAR, OBJECT) TO ROLE IQR_ADMIN_ROLE;

-- Test it
SELECT 'Testing debug version...' AS status;
CALL SP_ROUTE_QUERY_DEBUG('SELECT 1', CURRENT_ROLE());

-- Check if data was inserted
SELECT 'Checking T_EXECUTION_LOG...' AS status;
SELECT * FROM T_EXECUTION_LOG ORDER BY created_at DESC LIMIT 1;

SELECT 'Checking T_ROUTING_DECISIONS...' AS status;
SELECT * FROM T_ROUTING_DECISIONS ORDER BY decided_at DESC LIMIT 1;
