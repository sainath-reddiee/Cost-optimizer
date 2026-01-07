"""
IQR Proxy Server - Metadata Collector
Collects table metadata from Snowflake
"""
import snowflake.connector
from typing import Dict, List, Any
import config
import hashlib

class MetadataCollector:
    def __init__(self, sf_connection):
        self.conn = sf_connection
        self.cache = {}  # In-memory cache
    
    def collect_metadata(self, tables: List[str]) -> Dict[str, Any]:
        """
        Collect metadata for list of tables.
        Returns metadata with table stats and total size.
        """
        table_stats = []
        
        for table_name in tables:
            # Parse table name (handle schema.table or just table)
            parts = table_name.split('.')
            if len(parts) == 3:
                db_name, schema_name, tbl_name = parts
            elif len(parts) == 2:
                db_name = config.SNOWFLAKE_DATABASE
                schema_name, tbl_name = parts
            else:
                db_name = config.SNOWFLAKE_DATABASE
                schema_name = config.SNOWFLAKE_SCHEMA
                tbl_name = table_name
            
            # Normalize to uppercase and strip quotes
            db_name = db_name.strip('"').upper()
            schema_name = schema_name.strip('"').upper()
            tbl_name = tbl_name.strip('"').upper()
            
            cache_key = f"{db_name}:{schema_name}:{tbl_name}"
            
            # Check cache first
            stat = self.get_from_cache(cache_key)
            if not stat:
                # Cache miss - fetch from Snowflake
                stat = self.collect_table_stat(db_name, schema_name, tbl_name)
                if stat:
                    self.cache_table_stat(cache_key, stat)
            
            if stat:
                table_stats.append(stat)
        
        # Calculate total size
        total_size_bytes = sum(t.get('table_bytes', 0) for t in table_stats)
        total_size_mb = total_size_bytes / (1024 * 1024)
        
        return {
            'tables': table_stats,
            'total_dataset_size_mb': total_size_mb
        }
    
    def get_from_cache(self, cache_key: str) -> Dict[str, Any]:
        """Get metadata from in-memory cache"""
        return self.cache.get(cache_key)
    
    def cache_table_stat(self, cache_key: str, stat: Dict[str, Any]):
        """Store metadata in in-memory cache"""
        self.cache[cache_key] = stat
    
    def collect_table_stat(self, db: str, schema: str, table: str) -> Dict[str, Any]:
        """
        Collect table statistics from INFORMATION_SCHEMA.
        Returns dict with table_bytes, row_count, table_type.
        """
        try:
            cursor = self.conn.cursor()
            query = f"""
                SELECT bytes, row_count, table_type 
                FROM {db}.INFORMATION_SCHEMA.TABLES 
                WHERE table_schema = '{schema}' 
                  AND table_name = '{table}'
                LIMIT 1
            """
            cursor.execute(query)
            result = cursor.fetchone()
            cursor.close()
            
            if result:
                bytes_val, row_count, table_type = result
                return {
                    'table_name': table,
                    'table_bytes': bytes_val or 0,
                    'row_count': row_count or 0,
                    'table_type': table_type,
                    'source': 'INFORMATION_SCHEMA'
                }
            else:
                # Table not found - return estimate
                return {
                    'table_name': table,
                    'table_bytes': 1000 * 1024 * 1024,  # 1000 MB estimate
                    'source': 'ESTIMATE',
                    'reason': f'Table {db}.{schema}.{table} not found'
                }
        except Exception as e:
            # On error, return estimate
            return {
                'table_name': table,
                'table_bytes': 1000 * 1024 * 1024,
                'source': 'ESTIMATE',
                'error': str(e)
            }
