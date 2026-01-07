-- ============================================================================
-- Snowflake Native App: Intelligent Query Router (IQR)
-- Stored Procedure: SP_ROUTE_QUERY (OPTIMIZED)
-- ============================================================================
-- High-performance version that consolidates all routing logic into a single
-- procedure to minimize call overhead and latency.
--
-- Logic Consolidated:
-- 1. Query Analysis (using sqlparse)
-- 2. Metadata Collection (caching + info schema)
-- 3. Rule Evaluation (deterministic rules)
-- 4. Logging (async insert pattern)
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
PACKAGES = ('snowflake-snowpark-python==1.13.0', 'sqlparse==0.4.4')
HANDLER = 'main'
EXECUTE AS OWNER
AS
$$
import snowflake.snowpark as snowpark
from snowflake.snowpark.functions import col, lit
import sqlparse
from sqlparse.sql import IdentifierList, Identifier, Where, Function
from sqlparse.tokens import Keyword, DML
import hashlib
import json
import uuid
from datetime import datetime
import re

def main(session: snowpark.Session, query_sql: str, user_role: str, 
         request_id: str = None, execution_context: dict = None) -> dict:
    
    # Init execution ID
    execution_id = str(uuid.uuid4())
    if request_id is None:
        request_id = execution_id
    
    start_time = datetime.now()
    query_hash = hashlib.sha256(query_sql.encode()).hexdigest()
    
    try:
        # ====================================================================
        # STEP 1: FAST ANALYSIS (In-memory)
        # ====================================================================
        try:
            parsed = sqlparse.parse(query_sql)
            if not parsed:
                raise ValueError("Empty query")
            statement = parsed[0]
            
            # Extract tables & operations directly
            tables = extract_tables(statement)
            operations = detect_operations(query_sql, statement)
            complexity = classify_complexity(statement)
            
            analysis_result = {
                'tables': tables,
                'operations': operations,
                'complexity': complexity,
                'query_type': get_query_type(statement)
            }
        except Exception as e:
            # Conservative fallback on parse error
            return create_fallback_decision(execution_id, request_id, 100, f"Parse error: {str(e)}")

        # ====================================================================
        # STEP 2: METADATA COLLECTION (Cached)
        # ====================================================================
        table_stats = []
        tables_list = analysis_result.get('tables', [])
        
        # Batch cache check could be faster, but iterating is fine for < 10 tables
        for table_name in tables_list:
            # Parse table name parts and normalize
            parts = table_name.split('.')
            
            if len(parts) == 3:
                db_name, schema_name, tbl_name = parts[0], parts[1], parts[2]
            elif len(parts) == 2:
                # Default to IQR_APP if not specified
                db_name = 'IQR_APP'
                schema_name, tbl_name = parts[0], parts[1]
            else:
                # Single table name - use IQR_APP.APP as default
                db_name = 'IQR_APP'
                schema_name = 'APP'
                tbl_name = table_name
            
            # Normalize to uppercase for Snowflake
            db_name = db_name.upper()
            schema_name = schema_name.upper()
            tbl_name = tbl_name.upper()
            
            cache_key = f"{db_name}:{schema_name}:{tbl_name}"
            
            # Inline cache check
            stat = get_from_cache(session, cache_key)
            if not stat:
                # Cache miss - fetch fresh
                stat = collect_table_stat(session, db_name, schema_name, tbl_name)
                if stat:
                    cache_table_stat(session, cache_key, stat)
            
            if stat:
                table_stats.append(stat)

        # Calculate total size in MB from bytes
        total_size_bytes = sum(t.get('table_bytes', 0) for t in table_stats)
        total_size_mb = total_size_bytes / (1024.0 * 1024.0)
        
        full_metadata = analysis_result
        full_metadata['tables'] = table_stats
        full_metadata['total_dataset_size_mb'] = total_size_mb

        # ====================================================================
        # STEP 3: RULE EVALUATION (In-memory)
        # ====================================================================
        config = {
            'dataset_size_threshold_mb': 500,
            'large_join_threshold_mb': 100
        }
        
        rule_evaluations = []
        decision = None
        
        # Rule 1: Dataset Size
        if total_size_mb > config['dataset_size_threshold_mb']:
            decision = create_decision_obj('SNOWFLAKE', 100, f"Dataset {total_size_mb}MB > {config['dataset_size_threshold_mb']}MB")
        
        # Rule 2: Window Functions
        elif operations.get('has_window_function'):
            decision = create_decision_obj('SNOWFLAKE', 100, "Window functions detected")
            
        # Rule 3: Large Joins
        elif operations.get('has_join') and any((t.get('table_bytes', 0) / (1024.0 * 1024.0)) > config['large_join_threshold_mb'] for t in table_stats):
            decision = create_decision_obj('SNOWFLAKE', 100, "Large join detected")
            
        # Rule 4: Mutations
        elif operations.get('has_mutation'):
            decision = create_decision_obj('SNOWFLAKE', 100, "Write operation (Mutation)")
            
        # Rule 5: Complex Ops
        elif operations.get('has_recursion') or operations.get('has_complex_aggregation'):
            decision = create_decision_obj('SNOWFLAKE', 95, "Complex operation detected")
            
        # Success: Route to DuckDB
        else:
            decision = create_decision_obj('DUCKDB', 90, "Query qualifies for acceleration")
            
            # Calculate credit savings
            credits_saved = 0.0
            if total_size_mb > 0:
                # Simple linear estimate (0.0002 credits per MB)
                credits_saved = total_size_mb * 0.0002
            
            # Format as string to guarantee no scientific notation
            # Display as fixed decimal: 0.0020 instead of 2.0e-3
            decision['estimated_credit_saved'] = f"{credits_saved:.4f}"


        # ====================================================================
        # STEP 4: LOGGING TO BOTH TABLES
        # ====================================================================
        try:
            # Properly escape JSON strings
            rule_evals_json = json.dumps(decision.get('rule_evaluations', [])).replace("'", "''")
            metadata_json = json.dumps(full_metadata).replace("'", "''")
            routing_reason_safe = decision['routing_reason'].replace("'", "''")
            
            # Convert credit string back to float for numeric column
            credit_value = float(decision['estimated_credit_saved']) if isinstance(decision['estimated_credit_saved'], str) else decision['estimated_credit_saved']
            
            # Insert into T_EXECUTION_LOG (execution metrics)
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
            session.sql(log_sql).collect()
            
            # Insert into T_ROUTING_DECISIONS (routing decision details)
            decision_id = str(uuid.uuid4())
            decision_sql = f"""
                INSERT INTO IQR_APP.APP.T_ROUTING_DECISIONS (
                    decision_id, execution_id, query_hash,
                    dataset_size_mb, query_complexity,
                    rule_evaluations, target_engine, confidence, reason,
                    metadata_snapshot
                ) VALUES (
                    '{decision_id}', '{execution_id}', '{query_hash}',
                    {total_size_mb}, '{full_metadata.get('complexity', 'UNKNOWN')}',
                    PARSE_JSON('{rule_evals_json}'),
                    '{decision['target_engine']}', {decision['confidence']}, '{routing_reason_safe}',
                    PARSE_JSON('{metadata_json}')
                )
            """
            session.sql(decision_sql).collect()
            
        except Exception as e:
            # Log error but don't fail the routing
            error_msg = str(e).replace("'", "''")
            try:
                session.sql(f"""
                    INSERT INTO IQR_APP.APP.T_EXECUTION_LOG (
                        execution_id, request_id, user_role, query_hash,
                        target_engine, routing_confidence, routing_reason,
                        estimated_credit_saved, fallback_plan,
                        status, fallback_reason
                    ) VALUES (
                        '{execution_id}', '{request_id}', '{user_role}', '{query_hash}',
                        'SNOWFLAKE', 100, 'Logging error - routed to Snowflake',
                        0.0, 'SNOWFLAKE',
                        'ERROR', '{error_msg}'
                    )
                """).collect()
            except:
                pass  # If even error logging fails, continue
            
        # Add metadata to return object
        decision['execution_id'] = execution_id
        decision['request_id'] = request_id
        return decision

    except Exception as e:
        # Failsafe
        return create_fallback_decision(execution_id, request_id, 100, f"Router Error: {str(e)}")


# ============================================================================
# HELPER FUNCTIONS (Inlined for Performance)
# ============================================================================

def create_decision_obj(engine, confidence, reason):
    return {
        'target_engine': engine,
        'confidence': confidence,
        'routing_reason': reason,
        'estimated_credit_saved': '0.0000',  # String to avoid scientific notation
        'fallback_plan': 'SNOWFLAKE',
        'rule_evaluations': [] # Simplified for speed
    }

def create_fallback_decision(exec_id, req_id, conf, reason):
    return {
        'execution_id': exec_id,
        'request_id': req_id,
        'target_engine': 'SNOWFLAKE',
        'confidence': conf,
        'routing_reason': reason,
        'estimated_credit_saved': '0.0000',  # String to avoid scientific notation 
        'fallback_plan': 'SNOWFLAKE'
    }

def extract_tables(statement):
    tables = []
    from_seen = False
    for token in statement.tokens:
        if from_seen:
            if isinstance(token, IdentifierList):
                for identifier in token.get_identifiers():
                    tables.append(str(identifier.get_real_name()))
            elif isinstance(token, Identifier):
                tables.append(str(token.get_real_name()))
            elif token.ttype is Keyword:
                from_seen = False
        elif token.ttype is Keyword and token.value.upper() in ('FROM', 'JOIN', 'INNER JOIN', 'LEFT JOIN', 'RIGHT JOIN', 'FULL JOIN'):
            from_seen = True
    return list(set([t for t in tables if t and t.upper() not in ('SELECT', 'WHERE', 'GROUP', 'ORDER', 'HAVING')]))

def detect_operations(query_sql, statement):
    q = query_sql.upper()
    return {
        'has_window_function': any(x in q for x in ['OVER', 'ROW_NUMBER', 'RANK', 'LEAD', 'LAG']),
        'has_join': 'JOIN' in q,
        'has_mutation': any(q.strip().startswith(x) for x in ['INSERT', 'UPDATE', 'DELETE', 'MERGE', 'CREATE', 'ALTER', 'Drop']),
        'has_recursion': 'WITH RECURSIVE' in q,
        'has_complex_aggregation': q.count('GROUP BY') > 1 or 'ROLLUP' in q or 'CUBE' in q
    }

def classify_complexity(statement):
    q = str(statement).upper()
    score = q.count('SELECT') - 1 + q.count('JOIN') + q.count('GROUP BY')
    if score == 0: return 'SIMPLE'
    elif score <= 3: return 'MEDIUM'
    return 'COMPLEX'

def get_query_type(statement):
    for token in statement.tokens:
        if token.ttype is DML: return token.value.upper()
    return 'UNKNOWN'

def get_from_cache(session, cache_key):
    try:
        res = session.sql(f"SELECT table_bytes, row_count, source FROM IQR_APP.APP.T_METADATA_CACHE WHERE cache_key = '{cache_key}' AND valid_until > CURRENT_TIMESTAMP() AND is_stale = FALSE LIMIT 1").collect()
        if res:
            r = res[0]
            return {
                'table_name': cache_key.split(':')[-1],
                'table_bytes': r['TABLE_BYTES'] or 0,  # Return bytes directly
                'row_count': r['ROW_COUNT'],
                'source': r['SOURCE']
            }
    except: return None
    return None

def collect_table_stat(session, db, schema, table):
    try:
        # Names are already uppercase from caller
        res = session.sql(f"""
            SELECT bytes, row_count, table_type 
            FROM {db}.INFORMATION_SCHEMA.TABLES 
            WHERE table_schema = '{schema}' 
              AND table_name = '{table}'
            LIMIT 1
        """).collect()
        
        if res:
            r = res[0]
            bytes_val = r['BYTES'] if r['BYTES'] is not None else 0
            row_count_val = r['ROW_COUNT'] if r['ROW_COUNT'] is not None else 0
            
            # Store bytes directly - no lossy conversion!
            return {
                'table_name': table,
                'table_bytes': bytes_val,  # Changed from size_mb
                'row_count': row_count_val,
                'table_type': r['TABLE_TYPE'],
                'source': 'INFORMATION_SCHEMA'
            }
        
        # Table not found - return conservative estimate
        return {
            'table_name': table,
            'table_bytes': 1000 * 1024 * 1024,  # 1000 MB in bytes
            'source': 'ESTIMATE',
            'reason': f'Table {db}.{schema}.{table} not found in INFORMATION_SCHEMA'
        }
    except Exception as e:
        # On error, return conservative estimate with error details
        return {
            'table_name': table,
            'table_bytes': 1000 * 1024 * 1024,  # 1000 MB in bytes
            'source': 'ESTIMATE',
            'error': str(e),
            'reason': f'Error querying {db}.{schema}.{table}: {str(e)}'
        }

def cache_table_stat(session, key, stat):
    try:
        parts = key.split(':')
        if len(parts) != 3:
            return  # Invalid key format
            
        valid_until = "CURRENT_TIMESTAMP() + INTERVAL '1 HOUR'"
        
        # Get bytes directly - no conversion needed!
        table_bytes = stat.get('table_bytes', 0)
        row_count = stat.get('row_count')
        table_type = stat.get('table_type', 'BASE TABLE')
        source = stat.get('source', 'UNKNOWN')
        
        # Calculate avg_row_width if we have both bytes and row_count
        avg_row_width = 'NULL'
        if row_count and row_count > 0 and table_bytes > 0:
            avg_row_width = int(table_bytes / row_count)
        
        # Format row_count for SQL
        row_count_sql = row_count if row_count is not None else 'NULL'
        
        # Escape single quotes in table_type
        table_type_safe = table_type.replace("'", "''")
        source_safe = source.replace("'", "''")
        
        insert_sql = f"""
            INSERT INTO IQR_APP.APP.T_METADATA_CACHE (
                cache_id, 
                cache_key, 
                database_name, 
                schema_name, 
                table_name, 
                table_type, 
                table_bytes, 
                row_count, 
                avg_row_width,
                file_count,
                total_file_size_bytes,
                cached_at, 
                valid_until, 
                source, 
                last_table_modified_at,
                is_stale, 
                created_at,
                updated_at
            ) VALUES (
                '{str(uuid.uuid4())}', 
                '{key}', 
                '{parts[0]}', 
                '{parts[1]}', 
                '{parts[2]}',
                '{table_type_safe}',
                {table_bytes}, 
                {row_count_sql}, 
                {avg_row_width},
                NULL,
                NULL,
                CURRENT_TIMESTAMP(), 
                {valid_until}, 
                '{source_safe}', 
                NULL,
                FALSE, 
                CURRENT_TIMESTAMP(),
                NULL
            )
        """
        
        session.sql(insert_sql).collect()
        
    except Exception as e:
        # Log error but don't fail the routing
        # In production, you might want to log this to a separate error table
        pass  # Caching failure should not break routing

$$;

COMMENT ON PROCEDURE SP_ROUTE_QUERY(VARCHAR, VARCHAR, VARCHAR, OBJECT) IS 
  'Optimized unified router (Analysis + Stats + Rules + Logging) for low-latency decision making.';
