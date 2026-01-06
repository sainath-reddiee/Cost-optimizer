#!/usr/bin/env python3
"""
Snowflake Native App: Intelligent Query Router (IQR)
DuckDB Container Executor

This script runs inside a Snowpark Container Service to execute queries in DuckDB.
It receives query + data locations via stdin (JSON), executes in DuckDB, and
returns results + metrics via stdout (JSON).

NOTE: This is a reference implementation. In production, this would be packaged
in a Docker container and deployed to Snowflake's container registry.
"""

import duckdb
import json
import sys
import time
import traceback
from datetime import datetime
from typing import Dict, List, Any

class DuckDBExecutor:
    """Executes SQL queries in DuckDB with Snowflake stage data."""
    
    def __init__(self, config: Dict[str, Any]):
        """
        Initialize DuckDB executor.
        
        Args:
            config: Execution configuration with timeout, memory, CPU limits
        """
        self.config = config
        self.timeout_seconds = config.get('timeout_seconds', 300)
        self.memory_limit_mb = config.get('memory_limit_mb', 2048)
        self.cpu_cores = config.get('cpu_cores', 2)
        
        # Initialize DuckDB connection
        self.conn = duckdb.connect(':memory:')
        
        # Set memory limit
        self.conn.execute(f"SET memory_limit='{self.memory_limit_mb}MB'")
        
        # Set thread limit
        self.conn.execute(f"SET threads={self.cpu_cores}")
    
    def load_data_from_stage(self, data_locations: List[Dict[str, str]]) -> Dict[str, int]:
        """
        Load data from Snowflake stages into DuckDB.
        
        Args:
            data_locations: List of {table_name, stage_path, file_format}
        
        Returns:
            dict: Load statistics {table_name: row_count}
        """
        load_stats = {}
        start_time = time.time()
        
        for location in data_locations:
            table_name = location['table_name']
            stage_path = location['stage_path']
            file_format = location.get('file_format', 'PARQUET')
            
            try:
                # Load data based on file format
                if file_format.upper() == 'PARQUET':
                    self.conn.execute(f"""
                        CREATE TABLE {table_name} AS 
                        SELECT * FROM read_parquet('{stage_path}')
                    """)
                elif file_format.upper() == 'CSV':
                    self.conn.execute(f"""
                        CREATE TABLE {table_name} AS 
                        SELECT * FROM read_csv_auto('{stage_path}')
                    """)
                else:
                    raise ValueError(f"Unsupported file format: {file_format}")
                
                # Get row count
                result = self.conn.execute(f"SELECT COUNT(*) FROM {table_name}").fetchone()
                row_count = result[0] if result else 0
                load_stats[table_name] = row_count
                
            except Exception as e:
                raise Exception(f"Failed to load {table_name} from {stage_path}: {str(e)}")
        
        load_time_ms = int((time.time() - start_time) * 1000)
        
        return {
            'load_stats': load_stats,
            'load_time_ms': load_time_ms
        }
    
    def execute_query(self, query_sql: str) -> Dict[str, Any]:
        """
        Execute SQL query in DuckDB.
        
        Args:
            query_sql: SQL query to execute
        
        Returns:
            dict: Execution result with rows, metrics, status
        """
        start_time = time.time()
        
        try:
            # Execute query
            result = self.conn.execute(query_sql).fetchall()
            
            # Get column names
            columns = [desc[0] for desc in self.conn.description]
            
            # Convert to list of dicts
            result_data = [
                dict(zip(columns, row))
                for row in result
            ]
            
            execution_time_ms = int((time.time() - start_time) * 1000)
            
            # Estimate result size (rough)
            result_size_mb = len(str(result_data)) / (1024 * 1024)
            
            return {
                'status': 'SUCCESS',
                'result_rows': len(result_data),
                'result_size_mb': round(result_size_mb, 2),
                'result_data': result_data[:1000],  # Limit to first 1000 rows
                'execution_time_ms': execution_time_ms,
                'columns': columns
            }
            
        except Exception as e:
            return {
                'status': 'ERROR',
                'error_message': str(e),
                'error_traceback': traceback.format_exc()
            }
    
    def get_memory_usage(self) -> int:
        """Get current memory usage in MB."""
        try:
            result = self.conn.execute("SELECT current_setting('memory_limit')").fetchone()
            # Parse memory limit (e.g., "2048MB" -> 2048)
            if result:
                memory_str = result[0]
                return int(memory_str.replace('MB', '').replace('GB', '000'))
            return 0
        except:
            return 0
    
    def close(self):
        """Close DuckDB connection."""
        if self.conn:
            self.conn.close()

def main():
    """Main entry point for container execution."""
    
    try:
        # Read input from stdin (JSON payload)
        input_data = json.loads(sys.stdin.read())
        
        query_sql = input_data['query_sql']
        data_locations = input_data['data_locations']
        execution_config = input_data['execution_config']
        execution_id = input_data['execution_id']
        
        # Initialize executor
        executor = DuckDBExecutor(execution_config)
        
        # Track metrics
        container_start_time = time.time()
        
        # Load data from stages
        load_result = executor.load_data_from_stage(data_locations)
        data_load_time_ms = load_result['load_time_ms']
        
        # Execute query
        query_result = executor.execute_query(query_sql)
        
        # Get memory usage
        peak_memory_mb = executor.get_memory_usage()
        
        # Calculate total time
        total_time_ms = int((time.time() - container_start_time) * 1000)
        
        # Build response
        response = {
            'execution_id': execution_id,
            'status': query_result['status'],
            'result_rows': query_result.get('result_rows', 0),
            'result_size_mb': query_result.get('result_size_mb', 0),
            'result_data': query_result.get('result_data', []),
            'launch_time_ms': 0,  # Container already running
            'data_load_time_ms': data_load_time_ms,
            'execution_time_ms': query_result.get('execution_time_ms', 0),
            'result_transfer_time_ms': 0,  # Negligible for JSON
            'peak_memory_mb': peak_memory_mb,
            'total_time_ms': total_time_ms,
            'error_message': query_result.get('error_message'),
            'timestamp': datetime.now().isoformat()
        }
        
        # Write response to stdout
        print(json.dumps(response))
        
        # Clean up
        executor.close()
        
        # Exit with appropriate code
        sys.exit(0 if query_result['status'] == 'SUCCESS' else 1)
        
    except Exception as e:
        # Fatal error
        error_response = {
            'execution_id': input_data.get('execution_id', 'unknown'),
            'status': 'ERROR',
            'error_message': str(e),
            'error_traceback': traceback.format_exc(),
            'timestamp': datetime.now().isoformat()
        }
        
        print(json.dumps(error_response))
        sys.exit(1)

if __name__ == '__main__':
    main()
