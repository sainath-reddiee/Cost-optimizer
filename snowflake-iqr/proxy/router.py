"""
IQR Proxy Server - Query Router
Ported from sp_route_query.sql to Python
"""
import hashlib
import sqlparse
from sqlparse.sql import IdentifierList, Identifier, Where, Function
from sqlparse.tokens import Keyword, DML
from typing import Dict, List, Any
import config

def analyze_query(sql: str) -> Dict[str, Any]:
    """
    Analyze SQL query to extract tables and operations.
    Ported from sp_route_query.sql analysis logic.
    """
    parsed = sqlparse.parse(sql)[0]
    
    # Extract query type
    query_type = get_query_type(parsed)
    
    # Extract tables
    tables = extract_tables(parsed)
    
    # Detect operations
    operations = {
        'has_window_function': has_window_function(parsed),
        'has_join': has_join(parsed),
        'has_mutation': query_type in ['INSERT', 'UPDATE', 'DELETE', 'MERGE'],
        'has_recursion': 'WITH RECURSIVE' in sql.upper(),
        'has_complex_aggregation': has_complex_aggregation(parsed)
    }
    
    # Calculate complexity
    complexity = calculate_complexity(operations)
    
    return {
        'query_type': query_type,
        'tables': tables,
        'operations': operations,
        'complexity': complexity
    }

def extract_tables(parsed) -> List[str]:
    """Extract table names from parsed SQL"""
    tables = []
    from_seen = False
    
    for token in parsed.tokens:
        # Skip whitespace
        if token.is_whitespace:
            continue
            
        if from_seen:
            # Get the next non-whitespace token after FROM
            if isinstance(token, IdentifierList):
                for identifier in token.get_identifiers():
                    table_name = str(identifier).strip()
                    tables.append(table_name)
            elif isinstance(token, Identifier):
                table_name = str(token).strip()
                tables.append(table_name)
            elif not token.is_keyword:
                # Fallback: treat as table name if it's not a keyword
                table_name = str(token).strip()
                if table_name and table_name.upper() not in ['LIMIT', 'WHERE', 'ORDER', 'GROUP']:
                    tables.append(table_name)
            from_seen = False
        
        if token.ttype is Keyword and token.value.upper() == 'FROM':
            from_seen = True
    
    return tables

def get_query_type(parsed) -> str:
    """Get query type (SELECT, INSERT, etc.)"""
    for token in parsed.tokens:
        if token.ttype is DML:
            return token.value.upper()
    return 'UNKNOWN'

def has_window_function(parsed) -> bool:
    """Check if query has window functions"""
    sql_upper = str(parsed).upper()
    window_keywords = ['OVER (', 'PARTITION BY', 'ROW_NUMBER', 'RANK', 'DENSE_RANK', 'LAG', 'LEAD']
    return any(kw in sql_upper for kw in window_keywords)

def has_join(parsed) -> bool:
    """Check if query has JOINs"""
    sql_upper = str(parsed).upper()
    return 'JOIN' in sql_upper

def has_complex_aggregation(parsed) -> bool:
    """Check for complex aggregations"""
    sql_upper = str(parsed).upper()
    return 'GROUP BY' in sql_upper and 'HAVING' in sql_upper

def calculate_complexity(operations: Dict[str, bool]) -> str:
    """Calculate query complexity score"""
    score = sum([
        operations.get('has_window_function', False) * 2,
        operations.get('has_join', False) * 1,
        operations.get('has_mutation', False) * 2,
        operations.get('has_recursion', False) * 3,
        operations.get('has_complex_aggregation', False) * 1
    ])
    
    if score == 0:
        return 'SIMPLE'
    elif score <= 3:
        return 'MEDIUM'
    else:
        return 'COMPLEX'

def evaluate_routing_rules(metadata: Dict[str, Any]) -> Dict[str, Any]:
    """
    Evaluate routing rules to decide target engine.
    Ported from sp_route_query.sql rule evaluation logic.
    """
    operations = metadata.get('operations', {})
    total_size_mb = metadata.get('total_dataset_size_mb', 0)
    table_stats = metadata.get('tables', [])
    
    # Rule 1: Dataset size check
    if total_size_mb > config.DATASET_SIZE_THRESHOLD_MB:
        return create_decision('SNOWFLAKE', 100, f"Dataset {total_size_mb}MB > {config.DATASET_SIZE_THRESHOLD_MB}MB")
    
    # Rule 2: Window functions
    if operations.get('has_window_function'):
        return create_decision('SNOWFLAKE', 100, "Window functions detected")
    
    # Rule 3: Large joins
    if operations.get('has_join'):
        for table in table_stats:
            table_size_mb = table.get('table_bytes', 0) / (1024 * 1024)
            if table_size_mb > config.LARGE_JOIN_THRESHOLD_MB:
                return create_decision('SNOWFLAKE', 100, "Large join detected")
    
    # Rule 4: Mutations
    if operations.get('has_mutation'):
        return create_decision('SNOWFLAKE', 100, "Write operation (Mutation)")
    
    # Rule 5: Complex operations
    if operations.get('has_recursion') or operations.get('has_complex_aggregation'):
        return create_decision('SNOWFLAKE', 95, "Complex operation detected")
    
    # Default: Route to DuckDB
    credits_saved = total_size_mb * 0.0002
    decision = create_decision('DUCKDB', 90, "Query qualifies for acceleration")
    decision['estimated_credit_saved'] = f"{credits_saved:.4f}"
    
    return decision

def create_decision(engine: str, confidence: int, reason: str) -> Dict[str, Any]:
    """Create routing decision object"""
    return {
        'target_engine': engine,
        'confidence': confidence,
        'routing_reason': reason,
        'estimated_credit_saved': '0.0000',
        'fallback_plan': 'SNOWFLAKE',
        'rule_evaluations': []
    }
