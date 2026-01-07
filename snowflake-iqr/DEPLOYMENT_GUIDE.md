# IQR Proxy v2.0 - Production Deployment Guide

## 🚀 Quick Start (5 Minutes)

### Prerequisites
- Python 3.11 (NOT 3.14)
- Snowflake account with IQR_APP database
- Snowflake role with appropriate permissions

---

## Step 1: Install Dependencies

```powershell
cd "C:\Users\satyasainath.p\Cost optimizer\snowflake-iqr\proxy"
py -3.11 -m pip install -r requirements.txt
```

---

## Step 2: Configure Credentials

Your `.env` file is already configured with your credentials.

**To update:**
```ini
# Edit proxy/.env
SNOWFLAKE_ACCOUNT=BPXADHC-GD29924
SNOWFLAKE_USER=SAINATH
SNOWFLAKE_PASSWORD=your_password
SNOWFLAKE_ROLE=IQR_ADMIN_ROLE
SNOWFLAKE_WAREHOUSE=IQR_WH
SNOWFLAKE_DATABASE=IQR_APP
SNOWFLAKE_SCHEMA=APP
```

---

## Step 3: Start the Proxy Server

```powershell
py -3.11 main_integrated.py
```

**Expected output:**
```
🚀 Starting IQR Proxy Server v2.0...
   Features: AI Intelligence + 16 Routing Rules
   Listening on: http://0.0.0.0:8000
INFO:     Uvicorn running on http://0.0.0.0:8000
```

---

## Step 4: Start the Dashboard (Optional)

**In a new terminal:**
```powershell
cd "C:\Users\satyasainath.p\Cost optimizer\snowflake-iqr\proxy"
streamlit run dashboard.py
```

**Dashboard URL:** http://localhost:8501

---

## Step 5: Test the System

### Option A: Use Dashboard
1. Go to http://localhost:8501
2. Navigate to "Query Tester"
3. Enter a test query
4. Click "Test Query"

### Option B: Use Python Script
```powershell
py -3.11 test_ai_intelligence.py
```

### Option C: Use curl
```powershell
curl -X POST http://localhost:8000/test-query `
  -H "Content-Type: application/json" `
  -d '{"sql": "SELECT * FROM T_CONFIG LIMIT 10", "user": "test_user"}'
```

---

## 📊 Available Endpoints

### Main Endpoints
- `GET /` - Service info
- `GET /health` - Health check
- `POST /query` - Execute query with routing
- `POST /test-query` - Test routing without execution

### Metrics & Monitoring
- `GET /metrics` - System metrics
- `GET /predictions/{user}` - Predicted next queries

---

## 🎯 Features Enabled

### ✅ AI-Powered Intelligence
- Semantic query understanding
- Urgency detection
- Intent classification
- Business context recognition

### ✅ Predictive Caching
- Pattern learning
- Query prediction
- Cache warming

### ✅ Automatic Optimization
- Query rewriting
- LIMIT addition
- Optimization hints

### ✅ 16 Routing Rules
- Executive priority
- Department budgets
- Time-based routing
- User learning profiles
- ML predictions
- And 11 more...

---

## 🔧 Configuration

### Routing Rules
Edit `routing_rules.yaml` to customize:
- Rule priorities
- Conditions
- Actions
- Thresholds

### System Settings
Edit `.env` to change:
- Snowflake connection
- Proxy host/port
- Log level
- Thresholds

---

## 📈 Monitoring

### View Metrics
```powershell
curl http://localhost:8000/metrics
```

### Dashboard
Access real-time dashboard at http://localhost:8501

---

## 🐛 Troubleshooting

### Issue: "ModuleNotFoundError"
**Solution:**
```powershell
py -3.11 -m pip install -r requirements.txt
```

### Issue: "Password is empty"
**Solution:** Check `.env` file has correct credentials

### Issue: "Role not granted"
**Solution:** Run `FIX_PERMISSIONS.sql` in Snowflake

### Issue: "Port 8000 already in use"
**Solution:** Change `PROXY_PORT` in `.env`

---

## 🚢 Deploy to Production (Snowpark Container Services)

### 1. Build Docker Image
```powershell
cd "C:\Users\satyasainath.p\Cost optimizer\snowflake-iqr"
docker build -t iqr-proxy:v2.0 -f container/Dockerfile .
```

### 2. Push to Snowflake Registry
```sql
-- In Snowflake worksheet
CREATE IMAGE REPOSITORY IF NOT EXISTS IQR_APP.APP.IQR_IMAGES;

SHOW IMAGE REPOSITORIES IN SCHEMA IQR_APP.APP;
-- Copy the repository_url
```

```powershell
# Tag and push
docker tag iqr-proxy:v2.0 <repository_url>/iqr-proxy:v2.0
docker push <repository_url>/iqr-proxy:v2.0
```

### 3. Create Compute Pool
```sql
CREATE COMPUTE POOL IQR_POOL
  MIN_NODES = 1
  MAX_NODES = 3
  INSTANCE_FAMILY = CPU_X64_XS;
```

### 4. Create Service
```sql
CREATE SERVICE IQR_PROXY_SERVICE
  IN COMPUTE POOL IQR_POOL
  FROM SPECIFICATION $$
    spec:
      containers:
      - name: iqr-proxy
        image: <repository_url>/iqr-proxy:v2.0
        env:
          SNOWFLAKE_ACCOUNT: BPXADHC-GD29924
          SNOWFLAKE_USER: SAINATH
          SNOWFLAKE_PASSWORD: <password>
          SNOWFLAKE_WAREHOUSE: IQR_WH
          SNOWFLAKE_DATABASE: IQR_APP
          SNOWFLAKE_SCHEMA: APP
          SNOWFLAKE_ROLE: IQR_ADMIN_ROLE
      endpoints:
      - name: api
        port: 8000
        public: true
  $$;
```

### 5. Get Public Endpoint
```sql
SHOW ENDPOINTS IN SERVICE IQR_PROXY_SERVICE;
```

---

## 📚 Next Steps

1. ✅ Test locally (you are here)
2. ⏭️ Deploy to Snowpark
3. ⏭️ Get beta users
4. ⏭️ List on Snowflake Marketplace
5. ⏭️ Scale to production

---

## 🎬 Demo Video Script

**2-Minute Demo:**
1. Show dashboard (0:00-0:30)
2. Test urgent query → Snowflake (0:30-1:00)
3. Test exploratory query → DuckDB (1:00-1:30)
4. Show AI insights & optimizations (1:30-2:00)

---

## 💡 Tips

- Start with dashboard to visualize routing
- Test with your actual queries
- Monitor metrics to validate savings
- Adjust rules in `routing_rules.yaml`
- Check logs for debugging

---

## 📞 Support

- Documentation: Check `walkthrough.md`
- Issues: Review `troubleshooting` section
- Features: See `advanced_features_spec.md`
