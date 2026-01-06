-- ============================================================================
-- Snowflake Native App: Intelligent Query Router (IQR)
-- Stored Procedure: SP_REFRESH_METADATA_CACHE
-- ============================================================================
-- Admin procedure to manually refresh metadata cache
-- Bypasses 1-hour TTL and forces fresh collection
-- ============================================================================

CREATE OR REPLACE PROCEDURE SP_REFRESH_METADATA_CACHE(
  target_database VARCHAR DEFAULT NULL,
  target_schema VARCHAR DEFAULT NULL
)
RETURNS OBJECT
LANGUAGE PYTHON
RUNTIME_VERSION = '3.9'
PACKAGES = ('snowflake-snowpark-python==1.13.0')
EXECUTE AS OWNER
AS
$$
import snowflake.snowpark as snowpark
from datetime import datetime

def main(session: snowpark.Session, target_database: str = None, 
         target_schema: str = None) -> dict:
    """
    Refresh metadata cache for specified database/schema or all.
    
    Args:
        session: Snowpark session
        target_database: Optional database filter
        target_schema: Optional schema filter
    
    Returns:
        dict: Refresh statistics
    """
    
    start_time = datetime.now()
    
    try:
        # Build filter clause
        where_clause = "WHERE 1=1"
        if target_database:
            where_clause += f" AND database_name = '{target_database}'"
        if target_schema:
            where_clause += f" AND schema_name = '{target_schema}'"
        
        # Mark existing cache entries as stale
        session.sql(f"""
            UPDATE IQR_APP.APP.T_METADATA_CACHE
            SET is_stale = TRUE
            {where_clause}
        """).collect()
        
        # Get list of tables to refresh
        tables_query = f"""
            SELECT DISTINCT
                database_name,
                schema_name,
                table_name
            FROM IQR_APP.APP.T_METADATA_CACHE
            {where_clause}
        """
        
        tables = session.sql(tables_query).collect()
        
        refreshed_count = 0
        error_count = 0
        
        # Refresh each table
        for row in tables:
            db_name = row['DATABASE_NAME']
            schema_name = row['SCHEMA_NAME']
            table_name = row['TABLE_NAME']
            
            try:
                # Collect fresh statistics
                stat = collect_fresh_stat(session, db_name, schema_name, table_name)
                
                if stat:
                    # Update cache
                    update_cache(session, db_name, schema_name, table_name, stat)
                    refreshed_count += 1
                
            except Exception as e:
                error_count += 1
                print(f"Error refreshing {db_name}.{schema_name}.{table_name}: {str(e)}")
        
        end_time = datetime.now()
        duration_seconds = (end_time - start_time).total_seconds()
        
        return {
            'status': 'SUCCESS',
            'tables_refreshed': refreshed_count,
            'errors': error_count,
            'duration_seconds': round(duration_seconds, 2),
            'timestamp': str(datetime.now())
        }
        
    except Exception as e:
        return {
            'status': 'ERROR',
            'error_message': str(e)
        }

def collect_fresh_stat(session: snowpark.Session, db_name: str, 
                      schema_name: str, table_name: str) -> dict:
    """Collect fresh table statistics."""
    
    result = session.sql(f"""
        SELECT 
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
            'table_type': row['TABLE_TYPE'],
            'size_mb': round(size_mb, 2),
            'row_count': row['ROW_COUNT'],
            'avg_row_width': int(avg_row_width)
        }
    
    return None

def update_cache(session: snowpark.Session, db_name: str, schema_name: str, 
                table_name: str, stat: dict):
    """Update cache entry with fresh statistics."""
    
    cache_key = f"{db_name}:{schema_name}:{table_name}"
    
    session.sql(f"""
        UPDATE IQR_APP.APP.T_METADATA_CACHE
        SET 
            table_bytes = {int(stat['size_mb'] * 1024 * 1024)},
            row_count = {stat.get('row_count') if stat.get('row_count') else 'NULL'},
            avg_row_width = {stat['avg_row_width']},
            cached_at = CURRENT_TIMESTAMP(),
            valid_until = CURRENT_TIMESTAMP() + INTERVAL '1 HOUR',
            is_stale = FALSE,
            updated_at = CURRENT_TIMESTAMP()
        WHERE cache_key = '{cache_key}'
    """).collect()

# Entry point
return main(session, target_database, target_schema)
$$;

COMMENT ON PROCEDURE SP_REFRESH_METADATA_CACHE IS 
  'Admin procedure to manually refresh metadata cache, bypassing 1-hour TTL.';

-- Grant execute permission (admin-only)
GRANT USAGE ON PROCEDURE SP_REFRESH_METADATA_CACHE(VARCHAR, VARCHAR) TO ROLE IQR_ADMIN_ROLE;
