"""
IQR Proxy Server - Main FastAPI Application
Intercepts SQL queries and routes to DuckDB or Snowflake
"""
from fastapi import FastAPI, HTTPException
from pydantic import BaseModel
import snowflake.connector
import uuid
import hashlib
from datetime import datetime
from typing import Optional, Dict, Any

import config
from router import analyze_query, evaluate_routing_rules
from metadata_collector import MetadataCollector
from duckdb_executor import DuckDBExecutor
from snowflake_executor import SnowflakeExecutor

app = FastAPI(title="IQR Proxy Server", version="2.0.0")

# Global Snowflake connection (reused across requests)
sf_conn = None

class QueryRequest(BaseModel):
    sql: str
    role: Optional[str] = None
    warehouse: Optional[str] = None

class QueryResponse(BaseModel):
    success: bool
    rows: list
    row_count: int
    columns: list
    routing_metadata: Dict[str, Any]

def get_snowflake_connection():
    """Get or create Snowflake connection"""
    global sf_conn
    if sf_conn is None or sf_conn.is_closed():
        sf_conn = snowflake.connector.connect(
            account=config.SNOWFLAKE_ACCOUNT,
            user=config.SNOWFLAKE_USER,
            password=config.SNOWFLAKE_PASSWORD,
            warehouse=config.SNOWFLAKE_WAREHOUSE,
            database=config.SNOWFLAKE_DATABASE,
            schema=config.SNOWFLAKE_SCHEMA,
            role=config.SNOWFLAKE_ROLE
        )
    return sf_conn

@app.get("/health")
async def health_check():
    """Health check endpoint"""
    return {"status": "healthy", "version": "2.0.0"}

@app.post("/query", response_model=QueryResponse)
async def execute_query(request: QueryRequest):
    """
    Main query endpoint.
    Analyzes query, routes to DuckDB or Snowflake, returns results.
    """
    execution_id = str(uuid.uuid4())
    query_hash = hashlib.sha256(request.sql.encode()).hexdigest()
    
    try:
        # Get Snowflake connection
        conn = get_snowflake_connection()
        
        # Step 1: Analyze query
        analysis = analyze_query(request.sql)
        
        # Step 2: Collect metadata
        collector = MetadataCollector(conn)
        metadata = collector.collect_metadata(analysis['tables'])
        
        # Merge analysis and metadata
        full_metadata = {**analysis, **metadata}
        
        # Step 3: Evaluate routing rules
        decision = evaluate_routing_rules(full_metadata)
        
        # Step 4: Execute query based on decision
        if decision['target_engine'] == 'DUCKDB':
            executor = DuckDBExecutor(conn)
            result = executor.execute_query(request.sql, analysis['tables'])
            
            # Fallback to Snowflake if DuckDB fails
            if not result.get('success'):
                decision['target_engine'] = 'SNOWFLAKE'
                decision['routing_reason'] = f"DuckDB failed: {result.get('error')}, falling back to Snowflake"
                executor = SnowflakeExecutor(conn)
                result = executor.execute_query(request.sql)
        else:
            executor = SnowflakeExecutor(conn)
            result = executor.execute_query(request.sql)
        
        # Check if execution succeeded
        if not result.get('success'):
            raise HTTPException(status_code=500, detail=result.get('error'))
        
        # Add routing metadata
        routing_metadata = {
            'execution_id': execution_id,
            'target_engine': decision['target_engine'],
            'routing_reason': decision['routing_reason'],
            'estimated_credit_saved': decision['estimated_credit_saved'],
            'confidence': decision['confidence'],
            'dataset_size_mb': full_metadata.get('total_dataset_size_mb', 0)
        }
        
        return QueryResponse(
            success=True,
            rows=result['rows'],
            row_count=result['row_count'],
            columns=result['columns'],
            routing_metadata=routing_metadata
        )
    
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))

@app.get("/metrics")
async def get_metrics():
    """Metrics endpoint for monitoring"""
    return {
        "total_queries": 0,  # TODO: Implement metrics tracking
        "duckdb_routed": 0,
        "snowflake_routed": 0,
        "total_credits_saved": 0.0
    }

if __name__ == "__main__":
    import uvicorn
    uvicorn.run(app, host=config.PROXY_HOST, port=config.PROXY_PORT)
