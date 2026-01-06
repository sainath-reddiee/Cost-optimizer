-- ============================================================================
-- Snowflake Native App: Intelligent Query Router (IQR)
-- Stored Procedure: SP_GET_TABLE_STATS
-- ============================================================================
-- Collects metadata for tables from INFORMATION_SCHEMA and TABLE_STORAGE_METRICS
-- Uses 1-hour TTL cache to avoid repeated queries
-- ============================================================================

CREATE OR REPLACE PROCEDURE SP_GET_TABLE_STATS(table_list ARRAY)
RETURNS OBJECT
LANGUAGE PYTHON
RUNTIME_VERSION = '3.9'
PACKAGES = ('snowflake-snowpark-python==1.13.0')
EXECUTE AS OWNER
AS
$$
import snowflake.snowpark as snowpark
from snowflake.snowpark.functions import col, sum as sum_, avg, max as max_
from datetime import datetime, timedelta
import uuid

def main(session: snowpark.Session, table_list: list) -> dict:
    """
    Collect table statistics with caching.
    
    Args:
        session: Snowpark session
        table_list: List of table names to collect stats for
    
    Returns:
        dict: Table statistics with total dataset size
    """
    
    if not table_list:
        return {
            'tables': [],
            'total_dataset_size_mb': 0,
            'metadata_collection_time_ms': 0,
            'metadata_cache_hit': False
        }
    
    start_time = datetime.now()
    table_stats = []
    cache_hits = 0
    
    for table_name in table_list:
        # Parse table name (handle database.schema.table format)
        parts = table_name.split('.')
        if len(parts) == 3:
            db_name, schema_name, tbl_name = parts
        elif len(parts) == 2:
            db_name = session.get_current_database()
            schema_name, tbl_name = parts
        else:
            db_name = session.get_current_database()
            schema_name = session.get_current_schema()
            tbl_name = table_name
        
        # Check cache first
        cache_key = f"{db_name}:{schema_name}:{tbl_name}"
        cached_stat = get_from_cache(session, cache_key)
        
        if cached_stat:
            table_stats.append(cached_stat)
            cache_hits += 1
        else:
            # Collect from INFORMATION_SCHEMA
            stat = collect_table_stat(session, db_name, schema_name, tbl_name)
            if stat:
                table_stats.append(stat)
                # Cache the result
                cache_table_stat(session, cache_key, stat)
    
    # Calculate total dataset size
    total_size_mb = sum(stat.get('size_mb', 0) for stat in table_stats)
    
    end_time = datetime.now()
    collection_time_ms = int((end_time - start_time).total_seconds() * 1000)
    
    return {
        'tables': table_stats,
        'total_dataset_size_mb': total_size_mb,
        'metadata_collection_time_ms': collection_time_ms,
        'metadata_cache_hit': cache_hits > 0,
        'cache_hit_rate': round(100.0 * cache_hits / len(table_list), 2) if table_list else 0
    }

def get_from_cache(session: snowpark.Session, cache_key: str) -> dict:
    """Get table stats from cache if valid."""
    
    try:
        result = session.sql(f"""
            SELECT 
                table_bytes,
                row_count,
                avg_row_width,
                cached_at,
                source
            FROM IQR_APP.APP.T_METADATA_CACHE
            WHERE cache_key = '{cache_key}'
              AND valid_until > CURRENT_TIMESTAMP()
              AND is_stale = FALSE
            LIMIT 1
        """).collect()
        
        if result:
            row = result[0]
            size_mb = row['TABLE_BYTES'] / (1024 * 1024) if row['TABLE_BYTES'] else 0
            return {
                'table_name': cache_key.split(':')[-1],
                'size_mb': round(size_mb, 2),
                'row_count': row['ROW_COUNT'],
                'avg_row_width': row['AVG_ROW_WIDTH'],
                'from_cache': True,
                'source': row['SOURCE']
            }
        
        return None
        
    except Exception as e:
        # If cache query fails, return None (will collect fresh)
        return None

def collect_table_stat(session: snowpark.Session, db_name: str, schema_name: str, table_name: str) -> dict:
    """Collect table statistics from INFORMATION_SCHEMA."""
    
    try:
        # Try INFORMATION_SCHEMA first
        result = session.sql(f"""
            SELECT 
                table_catalog,
                table_schema,
                table_name,
                table_type,
                row_count,
                bytes
            FROM {db_name}.INFORMATION_SCHEMA.TABLES
            WHERE table_schema = '{schema_name}'
              AND table_name = '{table_name}'
            LIMIT 1
        """).collect()
        
        if result:
            row = result[0]
            size_mb = row['BYTES'] / (1024 * 1024) if row['BYTES'] else 0
            avg_row_width = (row['BYTES'] / row['ROW_COUNT']) if (row['BYTES'] and row['ROW_COUNT']) else 1024
            
            return {
                'table_name': table_name,
                'size_mb': round(size_mb, 2),
                'row_count': row['ROW_COUNT'],
                'avg_row_width': int(avg_row_width),
                'table_type': row['TABLE_TYPE'],
                'from_cache': False,
                'source': 'INFORMATION_SCHEMA'
            }
        
        # Fallback to TABLE_STORAGE_METRICS if available
        return collect_from_storage_metrics(session, db_name, schema_name, table_name)
        
    except Exception as e:
        # If collection fails, return conservative estimate
        return {
            'table_name': table_name,
            'size_mb': 1000,  # Conservative: assume 1 GB
            'row_count': None,
            'avg_row_width': 1024,
            'from_cache': False,
            'source': 'ESTIMATE',
            'error': str(e)
        }

def collect_from_storage_metrics(session: snowpark.Session, db_name: str, schema_name: str, table_name: str) -> dict:
    """Fallback: Collect from TABLE_STORAGE_METRICS (requires admin privileges)."""
    
    try:
        result = session.sql(f"""
            SELECT 
                table_name,
                active_bytes,
                time_travel_bytes,
                failsafe_bytes
            FROM SNOWFLAKE.ACCOUNT_USAGE.TABLE_STORAGE_METRICS
            WHERE table_catalog = '{db_name}'
              AND table_schema = '{schema_name}'
              AND table_name = '{table_name}'
              AND deleted = FALSE
            ORDER BY id DESC
            LIMIT 1
        """).collect()
        
        if result:
            row = result[0]
            total_bytes = (row['ACTIVE_BYTES'] or 0) + (row['TIME_TRAVEL_BYTES'] or 0) + (row['FAILSAFE_BYTES'] or 0)
            size_mb = total_bytes / (1024 * 1024)
            
            return {
                'table_name': table_name,
                'size_mb': round(size_mb, 2),
                'row_count': None,  # Not available in storage metrics
                'avg_row_width': 1024,  # Estimate
                'from_cache': False,
                'source': 'TABLE_STORAGE_METRICS'
            }
        
        # If not found, return conservative estimate
        return {
            'table_name': table_name,
            'size_mb': 1000,  # Conservative: assume 1 GB
            'row_count': None,
            'avg_row_width': 1024,
            'from_cache': False,
            'source': 'ESTIMATE'
        }
        
    except Exception as e:
        # If storage metrics unavailable, return conservative estimate
        return {
            'table_name': table_name,
            'size_mb': 1000,  # Conservative: assume 1 GB
            'row_count': None,
            'avg_row_width': 1024,
            'from_cache': False,
            'source': 'ESTIMATE',
            'error': str(e)
        }

def cache_table_stat(session: snowpark.Session, cache_key: str, stat: dict):
    """Cache table statistics for 1 hour."""
    
    try:
        parts = cache_key.split(':')
        db_name, schema_name, table_name = parts
        
        # Calculate valid_until (1 hour from now)
        valid_until_sql = "CURRENT_TIMESTAMP() + INTERVAL '1 HOUR'"
        
        # Insert into cache
        session.sql(f"""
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
                cached_at,
                valid_until,
                source,
                is_stale,
                created_at
            ) VALUES (
                '{str(uuid.uuid4())}',
                '{cache_key}',
                '{db_name}',
                '{schema_name}',
                '{table_name}',
                '{stat.get("table_type", "BASE TABLE")}',
                {int(stat.get('size_mb', 0) * 1024 * 1024)},
                {stat.get('row_count') if stat.get('row_count') else 'NULL'},
                {stat.get('avg_row_width', 1024)},
                CURRENT_TIMESTAMP(),
                {valid_until_sql},
                '{stat.get("source", "UNKNOWN")}',
                FALSE,
                CURRENT_TIMESTAMP()
            )
        """).collect()
        
    except Exception as e:
        # If caching fails, continue (not critical)
        pass

# Entry point
return main(session, table_list)
$$;

COMMENT ON PROCEDURE SP_GET_TABLE_STATS IS 
  'Collects table statistics from INFORMATION_SCHEMA with 1-hour TTL caching.';

-- Grant execute permission
GRANT USAGE ON PROCEDURE SP_GET_TABLE_STATS(ARRAY) TO ROLE IQR_USER_ROLE;
GRANT USAGE ON PROCEDURE SP_GET_TABLE_STATS(ARRAY) TO ROLE IQR_ADMIN_ROLE;
