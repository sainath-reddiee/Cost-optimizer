"""
IQR Proxy Server - Configuration
"""
import os
from dotenv import load_dotenv

# Load environment variables from .env file
load_dotenv()

# Snowflake Connection
SNOWFLAKE_ACCOUNT = os.getenv('SNOWFLAKE_ACCOUNT', 'your_account')
SNOWFLAKE_USER = os.getenv('SNOWFLAKE_USER', 'IQR_SERVICE_USER')
SNOWFLAKE_PASSWORD = os.getenv('SNOWFLAKE_PASSWORD', '')
SNOWFLAKE_WAREHOUSE = os.getenv('SNOWFLAKE_WAREHOUSE', 'IQR_WH')
SNOWFLAKE_DATABASE = os.getenv('SNOWFLAKE_DATABASE', 'IQR_APP')
SNOWFLAKE_SCHEMA = os.getenv('SNOWFLAKE_SCHEMA', 'APP')
SNOWFLAKE_ROLE = os.getenv('SNOWFLAKE_ROLE', 'IQR_ADMIN_ROLE')

# Routing Rules Configuration
DATASET_SIZE_THRESHOLD_MB = int(os.getenv('DATASET_SIZE_THRESHOLD_MB', '500'))
LARGE_JOIN_THRESHOLD_MB = int(os.getenv('LARGE_JOIN_THRESHOLD_MB', '100'))
CACHE_TTL_HOURS = int(os.getenv('CACHE_TTL_HOURS', '1'))

# DuckDB Configuration
DUCKDB_MEMORY_LIMIT = os.getenv('DUCKDB_MEMORY_LIMIT', '4GB')
DUCKDB_THREADS = int(os.getenv('DUCKDB_THREADS', '4'))

# Proxy Server Configuration
PROXY_HOST = os.getenv('PROXY_HOST', '0.0.0.0')
PROXY_PORT = int(os.getenv('PROXY_PORT', '8000'))
LOG_LEVEL = os.getenv('LOG_LEVEL', 'INFO')
