"""
IQR Proxy Server - DuckDB Executor
Executes queries in DuckDB
"""
import duckdb
import snowflake.connector
from typing import Dict, List, Any
import config

class DuckDBExecutor:
    def __init__(self, sf_connection):
        self.sf_conn = sf_connection
        self.duckdb_conn = None
    
    def execute_query(self, sql: str, tables: List[str]) -> Dict[str, Any]:
        """
        Execute query in DuckDB.
        1. Load data from Snowflake
        2. Execute query
        3. Return results
        """
        try:
            # Initialize DuckDB
            if not self.duckdb_conn:
                self.duckdb_conn = duckdb.connect(':memory:')
                self.duckdb_conn.execute(f"SET memory_limit='{config.DUCKDB_MEMORY_LIMIT}'")
                self.duckdb_conn.execute(f"SET threads={config.DUCKDB_THREADS}")
            
            # Load tables from Snowflake into DuckDB
            normalized_sql = sql
            table_mapping = {}  # Track original -> simple name mapping
            
            for table in tables:
                self.load_table_from_snowflake(table)
                # Replace fully qualified names with simple names in SQL
                # e.g. "SELECT * FROM DB.SCHEMA.TABLE" -> "SELECT * FROM TABLE"
                parts = table.split('.')
                if len(parts) > 1:
                    simple_name = parts[-1].strip('"')
                    table_mapping[table] = simple_name
                    # Replace all variations (with/without quotes, different cases)
                    for variation in [table, table.upper(), table.lower(), f'"{table}"']:
                        normalized_sql = normalized_sql.replace(variation, simple_name)
            
            # Always use normalized SQL for DuckDB execution
            result = self.duckdb_conn.execute(normalized_sql).fetchall()
            columns = [desc[0] for desc in self.duckdb_conn.description]
            
            # Format results
            rows = []
            for row in result:
                rows.append(dict(zip(columns, row)))
            
            return {
                'success': True,
                'rows': rows,
                'row_count': len(rows),
                'columns': columns
            }
        
        except Exception as e:
            return {
                'success': False,
                'error': str(e),
                'fallback_required': True
            }
    
    def load_table_from_snowflake(self, table_name: str):
        """
        Load table data from Snowflake into DuckDB.
        Uses Snowflake connector to fetch data.
        """
        try:
            # Parse table name
            parts = table_name.split('.')
            if len(parts) == 1:
                full_table_name = f"{config.SNOWFLAKE_DATABASE}.{config.SNOWFLAKE_SCHEMA}.{table_name}"
            elif len(parts) == 2:
                full_table_name = f"{config.SNOWFLAKE_DATABASE}.{table_name}"
            else:
                full_table_name = table_name
            
            # Fetch data from Snowflake
            cursor = self.sf_conn.cursor()
            cursor.execute(f"SELECT * FROM {full_table_name}")
            
            # Get column names
            columns = [desc[0] for desc in cursor.description]
            
            # Fetch all rows
            rows = cursor.fetchall()
            cursor.close()
            
            # Create table in DuckDB
            if rows:
                # Create DataFrame-like structure
                placeholders = ','.join(['?' for _ in columns])
                col_defs = ','.join([f'"{col}" VARCHAR' for col in columns])
                
                # Create table
                simple_table_name = parts[-1] if parts else table_name
                self.duckdb_conn.execute(f"CREATE TABLE IF NOT EXISTS {simple_table_name} ({col_defs})")
                
                # Insert data
                self.duckdb_conn.executemany(
                    f"INSERT INTO {simple_table_name} VALUES ({placeholders})",
                    rows
                )
        
        except Exception as e:
            raise Exception(f"Failed to load table {table_name}: {str(e)}")
