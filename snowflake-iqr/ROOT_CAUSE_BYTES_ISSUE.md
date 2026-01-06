# ROOT CAUSE ANALYSIS: Metadata Cache Bytes Issue

## The Problem

The metadata cache was storing **incorrect byte values** due to a **lossy conversion** between bytes and megabytes.

### Example:
- **Actual table size**: 7168 bytes
- **Cached size**: 10485 bytes  
- **Error**: 46% (3317 bytes off!)

## Root Cause

The code was doing this:

```python
# Step 1: Get bytes from INFORMATION_SCHEMA
bytes_val = 7168

# Step 2: Convert to MB and round to 2 decimals
size_mb = round(7168 / (1024 * 1024), 2)  # = 0.01 MB (rounded UP from 0.00683...)

# Step 3: Convert back to bytes for caching
cached_bytes = int(0.01 * 1024 * 1024)  # = 10485 bytes ❌ WRONG!
```

**The rounding introduced a 46% error!**

## The Fix

**Stop converting between bytes and MB**. Store bytes directly:

```python
# Step 1: Get bytes from INFORMATION_SCHEMA
bytes_val = 7168

# Step 2: Store bytes directly (no conversion!)
cached_bytes = bytes_val  # = 7168 bytes ✓ CORRECT!

# Step 3: Convert to MB only when needed for display/comparison
size_mb = bytes_val / (1024.0 * 1024.0)  # = 0.00683... MB
```

## Changes Made

### 1. `collect_table_stat()` - Return bytes, not MB
```python
# Before:
return {
    'size_mb': round(bytes_val / (1024 * 1024), 2)  # ❌ Lossy
}

# After:
return {
    'table_bytes': bytes_val  # ✓ Exact
}
```

### 2. `cache_table_stat()` - Store bytes directly
```python
# Before:
table_bytes = int(stat.get('size_mb', 0) * 1024 * 1024)  # ❌ Lossy conversion

# After:
table_bytes = stat.get('table_bytes', 0)  # ✓ Direct storage
```

### 3. `get_from_cache()` - Return bytes
```python
# Before:
return {
    'size_mb': (r['TABLE_BYTES'] or 0) / (1024*1024)  # ❌ Unnecessary conversion
}

# After:
return {
    'table_bytes': r['TABLE_BYTES'] or 0  # ✓ Direct retrieval
}
```

### 4. Total size calculation - Convert only when needed
```python
# Before:
total_size_mb = sum(t.get('size_mb', 0) for t in table_stats)  # ❌ Already converted

# After:
total_size_bytes = sum(t.get('table_bytes', 0) for t in table_stats)
total_size_mb = total_size_bytes / (1024.0 * 1024.0)  # ✓ Convert once
```

### 5. Rule evaluation - Convert for comparison
```python
# Before:
any(t.get('size_mb', 0) > threshold for t in table_stats)  # ❌ Using pre-converted value

# After:
any((t.get('table_bytes', 0) / (1024.0 * 1024.0)) > threshold for t in table_stats)  # ✓ Convert for comparison
```

## Why This Matters

**Accurate metadata is critical for routing decisions:**

1. **Dataset Size Rule**: Routes queries to DuckDB only if total dataset < 500 MB
   - With 46% error, a 350 MB dataset could appear as 511 MB → wrong engine!
   
2. **Large Join Rule**: Rejects joins with tables > 100 MB
   - A 70 MB table could appear as 102 MB → wrong rejection!

3. **Credit Estimation**: Based on dataset size
   - Inaccurate size = inaccurate savings estimate

## Verification

After the fix, run this to verify:

```sql
SELECT 
    i.table_name,
    i.bytes AS actual_bytes,
    c.table_bytes AS cached_bytes,
    i.bytes - c.table_bytes AS difference,
    CASE 
        WHEN i.bytes = c.table_bytes THEN '✓ EXACT MATCH'
        ELSE '✗ MISMATCH'
    END AS status
FROM IQR_APP.INFORMATION_SCHEMA.TABLES i
JOIN T_METADATA_CACHE c 
    ON c.cache_key = 'IQR_APP:APP:' || i.table_name
WHERE i.table_schema = 'APP';
```

**Expected result**: `difference = 0` for all rows.

## Lesson Learned

**Never store derived/converted values when you can store the source value.**

- ✓ Store: bytes (source value)
- ✓ Convert: bytes → MB (when needed for display/comparison)
- ✗ Don't store: MB (derived value that loses precision)

This is a fundamental principle in data engineering: **preserve precision at the storage layer**.
