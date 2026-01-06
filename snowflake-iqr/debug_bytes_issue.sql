-- ============================================================================
-- DEBUG: Trace the exact data flow to find the bytes corruption
-- ============================================================================

USE ROLE IQR_ADMIN_ROLE;
USE SCHEMA IQR_APP.APP;

-- Step 1: What does INFORMATION_SCHEMA actually return?
SELECT 
    'INFORMATION_SCHEMA Direct Query' AS source,
    table_name,
    bytes AS raw_bytes,
    row_count AS raw_row_count,
    table_type
FROM IQR_APP.INFORMATION_SCHEMA.TABLES
WHERE table_schema = 'APP'
  AND table_name = 'T_CONFIG';

-- Step 2: What's in the cache?
SELECT 
    'Current Cache' AS source,
    table_name,
    table_bytes AS cached_bytes,
    row_count AS cached_row_count,
    source,
    cached_at
FROM T_METADATA_CACHE
WHERE table_name = 'T_CONFIG';

-- Step 3: Manual calculation - what SHOULD be cached
SELECT 
    'Manual Calculation' AS source,
    bytes AS original_bytes,
    ROUND(bytes / (1024.0 * 1024.0), 4) AS size_mb,
    (ROUND(bytes / (1024.0 * 1024.0), 4) * 1024 * 1024)::INT AS converted_back_to_bytes,
    bytes - (ROUND(bytes / (1024.0 * 1024.0), 4) * 1024 * 1024)::INT AS byte_difference
FROM IQR_APP.INFORMATION_SCHEMA.TABLES
WHERE table_schema = 'APP'
  AND table_name = 'T_CONFIG';

-- Step 4: Test the Python conversion logic
-- This simulates what the Python code does:
-- 1. Get bytes from INFORMATION_SCHEMA
-- 2. Convert to MB: bytes / (1024 * 1024)
-- 3. Round to 2 decimals
-- 4. Convert back to bytes: size_mb * 1024 * 1024

WITH source_data AS (
    SELECT 
        bytes AS original_bytes,
        row_count
    FROM IQR_APP.INFORMATION_SCHEMA.TABLES
    WHERE table_schema = 'APP' AND table_name = 'T_CONFIG'
),
python_simulation AS (
    SELECT 
        original_bytes,
        -- Step 1: Convert to MB (Python: bytes_val / (1024.0 * 1024.0))
        original_bytes / (1024.0 * 1024.0) AS size_mb_float,
        
        -- Step 2: Round to 2 decimals (Python: round(..., 2))
        ROUND(original_bytes / (1024.0 * 1024.0), 2) AS size_mb_rounded,
        
        -- Step 3: Convert back to bytes for cache (Python: int(stat.get('size_mb', 0) * 1024 * 1024))
        (ROUND(original_bytes / (1024.0 * 1024.0), 2) * 1024 * 1024)::INT AS cached_bytes,
        
        -- Calculate the error
        original_bytes - (ROUND(original_bytes / (1024.0 * 1024.0), 2) * 1024 * 1024)::INT AS rounding_error_bytes
    FROM source_data
)
SELECT 
    'Python Logic Simulation' AS test,
    original_bytes,
    size_mb_float,
    size_mb_rounded,
    cached_bytes,
    rounding_error_bytes,
    ROUND((rounding_error_bytes::FLOAT / original_bytes::FLOAT) * 100, 2) AS error_percentage
FROM python_simulation;
