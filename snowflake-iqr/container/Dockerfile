# Dockerfile for IQR Proxy Server
# Snowflake Native App: Intelligent Query Router (IQR) v2.0
#
# This container runs a FastAPI proxy server that intercepts SQL queries
# and routes them to either DuckDB or Snowflake based on routing rules.

FROM python:3.9-slim

# Install system dependencies
RUN apt-get update && apt-get install -y \
    gcc \
    g++ \
    && rm -rf /var/lib/apt/lists/*

# Set working directory
WORKDIR /app

# Copy proxy server code
COPY proxy/ /app/

# Install Python dependencies
RUN pip install --no-cache-dir -r requirements.txt

# Expose FastAPI port
EXPOSE 8000

# Set environment variables
ENV PROXY_HOST=0.0.0.0
ENV PROXY_PORT=8000
ENV DUCKDB_MEMORY_LIMIT=4GB
ENV DUCKDB_THREADS=4

# Health check
HEALTHCHECK --interval=30s --timeout=10s --start-period=5s --retries=3 \
    CMD python -c "import requests; requests.get('http://localhost:8000/health')"

# Entry point - run FastAPI server
CMD ["uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8000"]
