-- ============================================================================
-- IQR v2.0: Local Testing Script
-- ============================================================================
-- Test the proxy server locally before deploying to Snowpark Container Services
-- ============================================================================

-- Prerequisites:
-- 1. Python 3.9+ installed
-- 2. Docker installed (optional, for container testing)

-- ============================================================================
-- STEP 1: Install Dependencies Locally
-- ============================================================================

-- Run in terminal:
-- cd c:\Users\satyasainath.p\Cost optimizer\snowflake-iqr\proxy
-- pip install -r requirements.txt

-- ============================================================================
-- STEP 2: Set Environment Variables
-- ============================================================================

-- Windows PowerShell:
/*
$env:SNOWFLAKE_ACCOUNT = "your_account"
$env:SNOWFLAKE_USER = "your_username"
$env:SNOWFLAKE_PASSWORD = "your_password"
$env:SNOWFLAKE_WAREHOUSE = "IQR_WH"
$env:SNOWFLAKE_DATABASE = "IQR_APP"
$env:SNOWFLAKE_SCHEMA = "APP"
$env:SNOWFLAKE_ROLE = "IQR_ADMIN_ROLE"
*/

-- ============================================================================
-- STEP 3: Run Proxy Server Locally
-- ============================================================================

-- Run in terminal:
-- cd c:\Users\satyasainath.p\Cost optimizer\snowflake-iqr\proxy
-- python main.py

-- Server will start on http://localhost:8000

-- ============================================================================
-- STEP 4: Test with curl or Python
-- ============================================================================

-- Test health endpoint:
-- curl http://localhost:8000/health

-- Test query endpoint (PowerShell):
/*
$body = @{
    sql = "SELECT * FROM T_CONFIG LIMIT 10"
    role = "IQR_ADMIN_ROLE"
} | ConvertTo-Json

Invoke-RestMethod -Method Post -Uri "http://localhost:8000/query" -Body $body -ContentType "application/json"
*/

-- ============================================================================
-- STEP 5: Test with Python Client
-- ============================================================================

-- Create test_proxy.py:
/*
import requests

response = requests.post('http://localhost:8000/query', json={
    'sql': 'SELECT * FROM T_CONFIG LIMIT 10',
    'role': 'IQR_ADMIN_ROLE'
})

print(response.json())
*/

-- Run: python test_proxy.py

-- ============================================================================
-- STEP 6: Build Docker Image (Optional)
-- ============================================================================

-- cd c:\Users\satyasainath.p\Cost optimizer\snowflake-iqr
-- docker build -t iqr-proxy:latest -f container/Dockerfile .

-- ============================================================================
-- STEP 7: Run Docker Container Locally
-- ============================================================================

/*
docker run -p 8000:8000 \
  -e SNOWFLAKE_ACCOUNT=your_account \
  -e SNOWFLAKE_USER=your_username \
  -e SNOWFLAKE_PASSWORD=your_password \
  -e SNOWFLAKE_WAREHOUSE=IQR_WH \
  -e SNOWFLAKE_DATABASE=IQR_APP \
  -e SNOWFLAKE_SCHEMA=APP \
  -e SNOWFLAKE_ROLE=IQR_ADMIN_ROLE \
  iqr-proxy:latest
*/

-- Test: curl http://localhost:8000/health

-- ============================================================================
-- Expected Results
-- ============================================================================

-- Health check should return:
-- {"status": "healthy", "version": "2.0.0"}

-- Query should return:
-- {
--   "success": true,
--   "rows": [...],
--   "row_count": 10,
--   "columns": [...],
--   "routing_metadata": {
--     "execution_id": "...",
--     "target_engine": "DUCKDB",
--     "routing_reason": "Query qualifies for acceleration",
--     "estimated_credit_saved": "0.0020",
--     "confidence": 90,
--     "dataset_size_mb": 0.007
--   }
-- }
