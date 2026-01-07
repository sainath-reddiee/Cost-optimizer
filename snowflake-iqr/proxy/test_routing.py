import requests
import json

# Configuration
PROXY_URL = "http://localhost:8000/query"

# Test Query: Small dataset (should route to DuckDB)
payload = {
    "sql": "SELECT * FROM IQR_APP.APP.T_CONFIG LIMIT 10",
    "role": "IQR_ADMIN_ROLE"
}

print(f"Sending query to {PROXY_URL}...")
print(f"SQL: {payload['sql']}")

try:
    response = requests.post(PROXY_URL, json=payload)
    
    if response.status_code == 200:
        result = response.json()
        print("\n✅ Query Successful!")
        print(f"Target Engine: {result['routing_metadata']['target_engine']}")
        print(f"Reason: {result['routing_metadata']['routing_reason']}")
        print(f"Credits Saved: {result['routing_metadata']['estimated_credit_saved']}")
        print(f"Rows Returned: {result['row_count']}")
    else:
        print(f"\n❌ Error: {response.text}")

except Exception as e:
    print(f"\n❌ Connection Failed: {str(e)}")
    print("Make sure the proxy server is running: py -3.11 main.py")
