# IQR v2.0: Proxy Server - Quick Start Guide

## What Changed?

**v1.0 (Old)**: Stored procedure `SP_ROUTE_QUERY()` → Wakes up Snowflake warehouse ❌

**v2.0 (New)**: FastAPI proxy server → Runs in container, no warehouse wake-up ✅

---

## What You Need to Do

### Prerequisites
- **Python 3.9, 3.10, 3.11, or 3.12** is required.
- ⚠️ **DO NOT USE Python 3.14 (Preview)** - it is incompatible with Snowflake drivers.
- If you have Python 3.14, install Python 3.11 instead.

## Testing Locally (5 Minutes)

### 1. Install Dependencies
```bash
cd c:\Users\satyasainath.p\Cost optimizer\snowflake-iqr\proxy
# Ensure you are using the correct Python version
py -3.11 -m pip install -r requirements.txt
```

### 2. Configuration (Using .env file)
The project now uses a `.env` file for configuration, which is much easier than setting shell variables.
I have already created `proxy/.env` for you with your credentials.

**If you need to change them:**
Edit the `proxy/.env` file directly:
```ini
SNOWFLAKE_ACCOUNT=xy12345.us-east-1
SNOWFLAKE_USER=...
SNOWFLAKE_PASSWORD=...
# ...
```

### 3. Run Proxy Server
```bash
# IMPORTANT: Use py -3.11 to run with the correct dependencies
py -3.11 main.py
```

Server starts on `http://localhost:8000`

### 4. Test It
```powershell
# Health check
curl http://localhost:8000/health

# Run a query
$body = @{
    sql = "SELECT * FROM T_CONFIG LIMIT 10"
    role = "IQR_ADMIN_ROLE"
} | ConvertTo-Json

Invoke-RestMethod -Method Post -Uri "http://localhost:8000/query" -Body $body -ContentType "application/json"
```

**Expected Response**:
```json
{
  "success": true,
  "rows": [...],
  "routing_metadata": {
    "target_engine": "DUCKDB",
    "estimated_credit_saved": "0.0020"
  }
}
```

---

## Deploying to Snowpark Container Services (Future)

### 1. Build Docker Image
```bash
cd c:\Users\satyasainath.p\Cost optimizer\snowflake-iqr
docker build -t iqr-proxy:latest -f container/Dockerfile .
```

### 2. Push to Snowflake Registry
```bash
# Tag for Snowflake registry
docker tag iqr-proxy:latest <your-org-account>.registry.snowflakecomputing.com/iqr_app/public/iqr-proxy:latest

# Push
docker push <your-org-account>.registry.snowflakecomputing.com/iqr_app/public/iqr-proxy:latest
```

### 3. Create Snowpark Container Service
```sql
-- Run in Snowflake
CREATE COMPUTE POOL IQR_COMPUTE_POOL
  MIN_NODES = 1
  MAX_NODES = 3
  INSTANCE_FAMILY = CPU_X64_XS;

CREATE SERVICE IQR_PROXY_SERVICE
  IN COMPUTE POOL IQR_COMPUTE_POOL
  FROM SPECIFICATION $$
    spec:
      containers:
      - name: proxy
        image: <your-org-account>.registry.snowflakecomputing.com/iqr_app/public/iqr-proxy:latest
        env:
          SNOWFLAKE_ACCOUNT: <your-account>
          SNOWFLAKE_WAREHOUSE: IQR_WH
          SNOWFLAKE_DATABASE: IQR_APP
      endpoints:
      - name: proxy
        port: 8000
        public: true
  $$;
```

### 4. Get Service Endpoint
```sql
SHOW ENDPOINTS IN SERVICE IQR_PROXY_SERVICE;
```

Use the endpoint URL to connect your BI tools!

---

## What You Need to Do

1. **Test locally first** (follow steps above)
2. **Verify it works** with your Snowflake account
3. **Then deploy to container** (when ready for production)

---

## Key Benefits

✅ **No warehouse wake-up** for small queries
✅ **Transparent to users** - just change connection string
✅ **Works with BI tools** (Tableau, PowerBI, etc.)
✅ **Real cost savings** - DuckDB queries are free
