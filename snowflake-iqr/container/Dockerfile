# Dockerfile for DuckDB Container
# Snowflake Native App: Intelligent Query Router (IQR)
#
# NOTE: This is a reference Dockerfile. In production, you would:
# 1. Build this image: docker build -t iqr-duckdb:latest .
# 2. Push to Snowflake registry: docker push <registry>/iqr-duckdb:latest
# 3. Reference in manifest.yml

FROM python:3.9-slim

# Install system dependencies
RUN apt-get update && apt-get install -y \
    gcc \
    g++ \
    && rm -rf /var/lib/apt/lists/*

# Install Python dependencies
RUN pip install --no-cache-dir \
    duckdb==0.9.2 \
    snowflake-connector-python==3.6.0

# Copy executor script
COPY duckdb_executor.py /app/duckdb_executor.py

# Set working directory
WORKDIR /app

# Make script executable
RUN chmod +x duckdb_executor.py

# Set resource limits (can be overridden by Snowpark Container Services)
ENV DUCKDB_MEMORY_LIMIT=2048MB
ENV DUCKDB_THREADS=2

# Entry point
ENTRYPOINT ["python3", "/app/duckdb_executor.py"]
