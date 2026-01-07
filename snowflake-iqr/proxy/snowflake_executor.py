"""
IQR Proxy Server - Snowflake Executor
Forwards queries to Snowflake
"""
import snowflake.connector
from typing import Dict, List, Any

class SnowflakeExecutor:
    def __init__(self, sf_connection):
        self.conn = sf_connection
    
    def execute_query(self, sql: str) -> Dict[str, Any]:
        """
        Execute query in Snowflake.
        Simply forwards the query and returns results.
        """
        try:
            cursor = self.conn.cursor()
            cursor.execute(sql)
            
            # Get results
            rows = cursor.fetchall()
            columns = [desc[0] for desc in cursor.description]
            cursor.close()
            
            # Format results
            result_rows = []
            for row in rows:
                result_rows.append(dict(zip(columns, row)))
            
            return {
                'success': True,
                'rows': result_rows,
                'row_count': len(result_rows),
                'columns': columns
            }
        
        except Exception as e:
            return {
                'success': False,
                'error': str(e)
            }
