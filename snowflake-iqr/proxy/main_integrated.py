"""
IQR Proxy Server - Production Main Application
Integrates AI intelligence, routing rules, and execution engines
"""
from fastapi import FastAPI, HTTPException
from pydantic import BaseModel
from typing import Optional, Dict, Any
import uvicorn
from datetime import datetime

# Import all components
import config
from query_intelligence import QueryIntelligence
from rule_engine import RuleEngine
from router_advanced import analyze_query, evaluate_routing_rules
from metadata_collector import MetadataCollector
from duckdb_executor import DuckDBExecutor
from snowflake_executor import SnowflakeExecutor
import snowflake.connector

# Initialize components
app = FastAPI(title="IQR Proxy Server", version="2.0")
query_intelligence = QueryIntelligence()

# Global connection and metadata collector (initialized on first use)
sf_conn = None
metadata_collector = None

class QueryRequest(BaseModel):
    sql: str
    user: Optional[str] = "unknown"
    user_role: Optional[str] = "USER"
    department: Optional[str] = "unknown"
    source_tool: Optional[str] = None
    deadline_seconds: Optional[int] = None

class QueryResponse(BaseModel):
    success: bool
    rows: list
    row_count: int
    routing_metadata: Dict[str, Any]
    ai_insights: Optional[Dict[str, Any]] = None
    optimizations: Optional[list] = None

def get_snowflake_connection():
    """Get or create Snowflake connection"""
    global sf_conn, metadata_collector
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
        # Initialize metadata collector with connection
        metadata_collector = MetadataCollector(sf_conn)
    return sf_conn

@app.get("/")
def root():
    """Root endpoint"""
    return {
        "service": "IQR Proxy Server v2.0",
        "status": "running",
        "features": [
            "16 advanced routing rules",
            "AI-powered query intelligence",
            "Semantic understanding",
            "Predictive caching",
            "Automatic optimization"
        ]
    }

@app.get("/health")
def health_check():
    """Health check endpoint"""
    return {"status": "healthy", "timestamp": datetime.now().isoformat()}

@app.post("/query", response_model=QueryResponse)
async def execute_query(request: QueryRequest):
    """
    Main query execution endpoint with AI intelligence
    """
    try:
        # Step 1: AI Intelligence - Understand query intent
        ai_insights = query_intelligence.understand_intent(
            request.sql,
            user=request.user
        )
        
        # Step 2: AI Intelligence - Optimize query
        optimized_sql, optimizations = query_intelligence.optimize_query(request.sql)
        
        # Step 3: Analyze query structure
        analysis = analyze_query(
            optimized_sql,
            user=request.user,
            department=request.department,
            user_role=request.user_role,
            source_tool=request.source_tool
        )
        
        # Step 4: Collect metadata for tables
        conn = get_snowflake_connection()
        
        tables_metadata = []
        total_size_mb = 0
        
        for table in analysis['tables']:
            stats = metadata_collector.get_table_stats(table)
            if stats:
                tables_metadata.append(stats)
                total_size_mb += stats.get('size_mb', 0)
        
        # Step 5: Build routing context
        routing_context = {
            'sql': optimized_sql,
            'user': request.user,
            'user_role': request.user_role,
            'department': request.department,
            'source_tool': request.source_tool,
            'deadline_seconds': request.deadline_seconds,
            'operations': analysis['operations'],
            'total_dataset_size_mb': total_size_mb,
            'tables': tables_metadata,
            'ai_urgency': ai_insights['urgency_level'],
            'ai_intent': ai_insights['intent'],
            'ai_business_context': ai_insights['business_context']
        }
        
        # Step 6: Evaluate routing rules (with AI context)
        routing_decision = evaluate_routing_rules(routing_context)
        
        # Add AI insights to routing metadata
        routing_decision['ai_insights'] = ai_insights
        routing_decision['dataset_size_mb'] = total_size_mb
        
        # Step 7: Execute query on chosen engine
        target_engine = routing_decision['target_engine']
        
        if target_engine == 'DUCKDB':
            executor = DuckDBExecutor(conn)
            result = executor.execute_query(optimized_sql, analysis['tables'])
            
            if not result['success']:
                # Fallback to Snowflake
                routing_decision['routing_reason'] = f"DuckDB failed: {result.get('error', 'Unknown error')}, falling back to Snowflake"
                routing_decision['target_engine'] = 'SNOWFLAKE'
                target_engine = 'SNOWFLAKE'
                
                executor = SnowflakeExecutor(conn)
                result = executor.execute_query(optimized_sql)
        else:
            executor = SnowflakeExecutor(conn)
            result = executor.execute_query(optimized_sql)
        
        # Step 8: Record query for learning
        query_intelligence.record_query(request.user, request.sql, datetime.now())
        
        # Step 9: Return response
        return QueryResponse(
            success=result['success'],
            rows=result.get('rows', []),
            row_count=result.get('row_count', 0),
            routing_metadata=routing_decision,
            ai_insights=ai_insights,
            optimizations=optimizations if optimizations else None
        )
        
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))

@app.get("/metrics")
def get_metrics():
    """Get system metrics"""
    return {
        "total_queries": len(query_intelligence.query_history),
        "unique_users": len(query_intelligence.query_history.keys()),
        "cache_size": len(query_intelligence.query_cache),
        "learned_patterns": sum(len(v) for v in query_intelligence.query_sequences.values())
    }

@app.get("/predictions/{user}")
def get_predictions(user: str):
    """Get predicted next queries for a user"""
    predictions = query_intelligence.predict_next_queries(user)
    return {
        "user": user,
        "predictions": predictions,
        "count": len(predictions)
    }

@app.post("/test-query")
async def test_query(request: QueryRequest):
    """Test query routing without execution"""
    try:
        # Analyze and route, but don't execute
        ai_insights = query_intelligence.understand_intent(request.sql, request.user)
        optimized_sql, optimizations = query_intelligence.optimize_query(request.sql)
        
        analysis = analyze_query(
            optimized_sql,
            user=request.user,
            department=request.department,
            user_role=request.user_role
        )
        
        routing_context = {
            'sql': optimized_sql,
            'user': request.user,
            'user_role': request.user_role,
            'operations': analysis['operations'],
            'total_dataset_size_mb': 0,  # Placeholder
            'ai_urgency': ai_insights['urgency_level'],
            'ai_intent': ai_insights['intent']
        }
        
        routing_decision = evaluate_routing_rules(routing_context)
        
        return {
            "routing_decision": routing_decision,
            "ai_insights": ai_insights,
            "optimizations": optimizations,
            "analysis": analysis
        }
        
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))

if __name__ == "__main__":
    print("🚀 Starting IQR Proxy Server v2.0...")
    print(f"   Features: AI Intelligence + 16 Routing Rules")
    print(f"   Listening on: http://{config.PROXY_HOST}:{config.PROXY_PORT}")
    
    uvicorn.run(
        app,
        host=config.PROXY_HOST,
        port=config.PROXY_PORT,
        log_level=config.LOG_LEVEL.lower()
    )
