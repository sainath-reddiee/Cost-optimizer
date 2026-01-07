"""
IQR Proxy Server - Enhanced Router with Advanced Rules
Combines SQL analysis with rule-based routing
"""
import hashlib
import sqlparse
from sqlparse.sql import IdentifierList, Identifier
from sqlparse.tokens import Keyword, DML
from typing import Dict, List, Any, Optional
from datetime import datetime
import config
from rule_engine import RuleEngine

# Initialize rule engine
try:
    rule_engine = RuleEngine("routing_rules.yaml")
except FileNotFoundError:
    print("Warning: routing_rules.yaml not found, using basic routing")
    rule_engine = None

def analyze_query(sql: str, user: str = None, department: str = None, 
                 user_role: str = None, source_tool: str = None) -> Dict[str, Any]:
    """
    Analyze SQL query and apply advanced routing rules
    
    Args:
        sql: SQL query string
        user: Username (for user-based rules)
        department: Department name (for budget tracking)
        user_role: User role (for executive priority)
        source_tool: BI tool name (for dashboard detection)
    
    Returns:
        Analysis with routing decision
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
        'complexity': complexity,
        'user': user,
        'department': department,
        'user_role': user_role,
        'source_tool': source_tool
    }

def evaluate_routing_rules(metadata: Dict[str, Any]) -> Dict[str, Any]:
    """
    Evaluate routing rules using advanced rule engine
    
    Args:
        metadata: Query metadata including:
            - operations: detected operations
            - total_dataset_size_mb: total size
            - tables: table stats
            - user: username
            - department: department
            - user_role: user role
            - source_tool: BI tool
    
    Returns:
        Routing decision
    """
    # If rule engine is available, use it
    if rule_engine:
        try:
            # Build context for rule engine
            context = {
                'sql': metadata.get('sql', ''),
                'user': metadata.get('user', 'unknown'),
                'user_role': metadata.get('user_role', 'USER'),
                'department': metadata.get('department', 'unknown'),
                'query_size_mb': metadata.get('total_dataset_size_mb', 0),
                'tables': metadata.get('tables', []),
                'operations': metadata.get('operations', {}),
                'timestamp': datetime.now(),
                'source_tool': metadata.get('source_tool'),
                'deadline_seconds': metadata.get('deadline_seconds'),
                'is_scheduled': metadata.get('is_scheduled', False),
                'query_source': metadata.get('query_source', 'SQL_EDITOR'),
                'max_staleness_minutes': metadata.get('max_staleness_minutes', 0),
                'requires_validation': metadata.get('requires_validation', False)
            }
            
            # Evaluate rules
            decision = rule_engine.evaluate_rules(context)
            
            # Update learning profiles
            if decision['target_engine'] in ['DUCKDB', 'SNOWFLAKE']:
                rule_engine.update_user_profile(
                    context['user'],
                    context['query_size_mb']
                )
                rule_engine.update_query_pattern(context['sql'])
            
            return decision
            
        except Exception as e:
            print(f"Rule engine error: {e}, falling back to basic routing")
            # Fall through to basic routing
    
    # Fallback to basic routing if rule engine unavailable
    return evaluate_routing_rules_basic(metadata)

def evaluate_routing_rules_basic(metadata: Dict[str, Any]) -> Dict[str, Any]:
    """
    Basic routing rules (fallback when advanced rules unavailable)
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
