-- ============================================================================
-- Snowflake Native App: Intelligent Query Router (IQR)
-- Stored Procedure: SP_ANALYZE_QUERY
-- ============================================================================
-- Analyzes query structure using SQL parsing to extract:
-- - Table references
-- - Operation types (window functions, joins, mutations)
-- - Query complexity
-- - Result size estimation
-- ============================================================================

CREATE OR REPLACE PROCEDURE SP_ANALYZE_QUERY(query_sql VARCHAR)
RETURNS OBJECT
LANGUAGE PYTHON
RUNTIME_VERSION = '3.9'
PACKAGES = ('snowflake-snowpark-python==1.13.0', 'sqlparse==0.4.4')
EXECUTE AS OWNER
AS
$$
import snowflake.snowpark as snowpark
import sqlparse
from sqlparse.sql import IdentifierList, Identifier, Where, Function
from sqlparse.tokens import Keyword, DML
import re

def main(session: snowpark.Session, query_sql: str) -> dict:
    """
    Parse and analyze SQL query structure.
    
    Args:
        session: Snowpark session
        query_sql: SQL query to analyze
    
    Returns:
        dict: Query analysis with tables, operations, complexity
    """
    
    try:
        # Parse SQL
        parsed = sqlparse.parse(query_sql)
        
        if not parsed:
            return {'parse_error': 'Empty query'}
        
        statement = parsed[0]
        
        # Extract tables
        tables = extract_tables(statement)
        
        # Detect operations
        operations = detect_operations(query_sql, statement)
        
        # Classify complexity
        complexity = classify_complexity(statement)
        
        return {
            'tables': tables,
            'operations': operations,
            'complexity': complexity,
            'query_type': get_query_type(statement)
        }
        
    except Exception as e:
        # If parsing fails, return conservative estimate
        return {
            'parse_error': str(e),
            'conservative_estimate': True,
            'tables': [],
            'operations': {
                'has_window_function': True,  # Assume worst case
                'has_large_join': True,
                'has_mutation': False,
                'has_recursion': True,
                'has_complex_aggregation': True
            }
        }

def extract_tables(statement):
    """Extract table names from SQL statement."""
    tables = []
    
    # Look for FROM and JOIN clauses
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
    
    # Remove duplicates and None values
    tables = list(set([t for t in tables if t and t.upper() not in ('SELECT', 'WHERE', 'GROUP', 'ORDER', 'HAVING')]))
    
    return tables

def detect_operations(query_sql: str, statement) -> dict:
    """Detect various SQL operations."""
    
    query_upper = query_sql.upper()
    
    # Detect window functions
    window_keywords = ['OVER', 'ROW_NUMBER', 'RANK', 'DENSE_RANK', 'LAG', 'LEAD', 
                      'FIRST_VALUE', 'LAST_VALUE', 'PERCENT_RANK', 'CUME_DIST', 'NTILE']
    has_window = any(kw in query_upper for kw in window_keywords)
    
    # Detect joins
    join_keywords = ['JOIN', 'INNER JOIN', 'LEFT JOIN', 'RIGHT JOIN', 'FULL JOIN', 'CROSS JOIN']
    has_join = any(kw in query_upper for kw in join_keywords)
    
    # Detect mutations
    mutation_keywords = ['INSERT', 'UPDATE', 'DELETE', 'MERGE', 'TRUNCATE', 'CREATE', 'ALTER', 'DROP']
    has_mutation = any(query_upper.strip().startswith(kw) for kw in mutation_keywords)
    
    # Detect recursive CTEs
    has_recursion = 'WITH RECURSIVE' in query_upper
    
    # Detect complex aggregations (multiple GROUP BY levels, HAVING, etc.)
    has_complex_agg = (
        query_upper.count('GROUP BY') > 1 or
        'HAVING' in query_upper or
        'ROLLUP' in query_upper or
        'CUBE' in query_upper or
        'GROUPING SETS' in query_upper
    )
    
    return {
        'has_window_function': has_window,
        'has_join': has_join,
        'has_large_join': False,  # Will be determined by metadata
        'has_mutation': has_mutation,
        'has_recursion': has_recursion,
        'has_complex_aggregation': has_complex_agg
    }

def classify_complexity(statement) -> str:
    """Classify query complexity as SIMPLE, MEDIUM, or COMPLEX."""
    
    query_str = str(statement)
    query_upper = query_str.upper()
    
    # Count various complexity indicators
    complexity_score = 0
    
    # Subqueries
    complexity_score += query_upper.count('SELECT') - 1  # Subtract main SELECT
    
    # CTEs
    complexity_score += query_upper.count('WITH') * 2
    
    # Joins
    complexity_score += query_upper.count('JOIN')
    
    # Aggregations
    complexity_score += query_upper.count('GROUP BY')
    
    # Window functions
    complexity_score += query_upper.count('OVER')
    
    # Classify based on score
    if complexity_score == 0:
        return 'SIMPLE'
    elif complexity_score <= 3:
        return 'MEDIUM'
    else:
        return 'COMPLEX'

def get_query_type(statement) -> str:
    """Get query type (SELECT, INSERT, UPDATE, etc.)."""
    
    for token in statement.tokens:
        if token.ttype is DML:
            return token.value.upper()
    
    return 'UNKNOWN'

# Entry point
return main(session, query_sql)
$$;

COMMENT ON PROCEDURE SP_ANALYZE_QUERY IS 
  'Analyzes SQL query structure to extract tables, operations, and complexity.';

-- Grant execute permission
GRANT USAGE ON PROCEDURE SP_ANALYZE_QUERY(VARCHAR) TO ROLE IQR_USER_ROLE;
GRANT USAGE ON PROCEDURE SP_ANALYZE_QUERY(VARCHAR) TO ROLE IQR_ADMIN_ROLE;
