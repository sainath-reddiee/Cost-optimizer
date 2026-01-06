# Snowflake IQR - Bug Fixes Summary

## Date: 2026-01-06

### Issues Found and Fixed

#### 1. **Role Creation Order Issue** ✅ FIXED
- **Problem**: Tables were trying to grant permissions to roles that didn't exist yet
- **Error**: `IQR_ADMIN_ROLE does not exist or not authorized`
- **Fix**: Moved role creation (Step 2) before table creation (Step 3) in `setup.sql`
- **Files Modified**: `setup.sql`

#### 2. **Python UDF/Procedure Handler Missing** ✅ FIXED
- **Problem**: All Python UDFs and stored procedures were missing the required `HANDLER` property
- **Error**: `property handler must be specified`
- **Fix**: Added `HANDLER = 'function_name'` to all Python functions
- **Files Modified**:
  - `user-defined-functions/udf_estimate_credits.sql` - Added `HANDLER = 'estimate_credits'`
  - `stored-procedures/sp_analyze_query.sql` - Added `HANDLER = 'main'`
  - `stored-procedures/sp_evaluate_routing_rules.sql` - Added `HANDLER = 'main'`
  - `stored-procedures/sp_execute_duckdb.sql` - Added `HANDLER = 'main'`
  - `stored-procedures/sp_get_table_stats.sql` - Added `HANDLER = 'main'`
  - `stored-procedures/sp_log_execution.sql` - Added `HANDLER = 'main'`
  - `stored-procedures/sp_refresh_metadata_cache.sql` - Added `HANDLER = 'main'`
  - `stored-procedures/sp_route_query.sql` - Added `HANDLER = 'main'`

#### 3. **UDF Argument Type Specification** ✅ FIXED
- **Problem**: UDF calls required explicit argument type specification
- **Error**: `Argument types of function 'UDF_ESTIMATE_CREDITS' must be specified`
- **Fix**: Changed from `session.call()` to explicit SQL with type casting
- **Before**:
  ```python
  estimated_credits = session.call('UDF_ESTIMATE_CREDITS', dataset_size)
  ```
- **After**:
  ```python
  result = session.sql(f"SELECT UDF_ESTIMATE_CREDITS({dataset_size}::FLOAT) AS credits").collect()
  estimated_credits = float(result[0]['CREDITS']) if result else 0.0
  ```
- **Files Modified**: `stored-procedures/sp_route_query.sql`

#### 4. **CREATE INDEX Statements** ✅ FIXED (Previously)
- **Problem**: Snowflake doesn't support traditional `CREATE INDEX` statements
- **Fix**: Removed all `CREATE INDEX` statements and replaced with `CLUSTER BY` clauses
- **Files Modified**: `schema/tables.sql`

#### 5. **Stored Procedure Return Type Handling** ✅ FIXED
- **Problem**: `session.call()` returns Row objects that need conversion
- **Fix**: Added proper dict conversion: `dict(session.call(...))` 
- **Files Modified**: `stored-procedures/sp_route_query.sql`

### Files Generated

1. **`setup_flattened.sql`** - Complete deployment script (2,836 lines)
   - All `!source` commands replaced with inlined SQL
   - Ready to run directly in Snowsight
   - Includes all bug fixes above

### Verification Checklist

- [x] All Python functions have `HANDLER` property
- [x] Roles created before tables
- [x] No `CREATE INDEX` statements (using `CLUSTER BY` instead)
- [x] UDF calls use explicit SQL with type casting
- [x] Stored procedure calls properly handle return types
- [x] No `!source` commands in flattened script
- [x] All files use Snowflake-compatible syntax

### Deployment Instructions

1. Open `setup_flattened.sql` in Snowsight
2. Ensure you're using `ACCOUNTADMIN` or `SECURITYADMIN` role
3. Run the entire script
4. Verify success by checking:
   ```sql
   -- Check roles created
   SHOW ROLES LIKE 'IQR_%';
   
   -- Check tables created
   SHOW TABLES IN SCHEMA IQR_APP.APP;
   
   -- Check procedures created
   SHOW PROCEDURES IN SCHEMA IQR_APP.APP;
   
   -- Check functions created
   SHOW FUNCTIONS IN SCHEMA IQR_APP.APP;
   ```

### Known Limitations (Not Bugs)

1. **DuckDB Container Execution** - Currently simulated (v1.0 limitation)
2. **No Connection Pooling** - DuckDB containers launched per-query
3. **Read-Only Operations** - DuckDB execution is strictly read-only
4. **Configuration UI** - Out of scope for v1.0 (planned for v1.1)

### Testing Recommendations

1. Run `tests/test_routing_rules.sql` to verify routing logic
2. Call `SP_ROUTE_QUERY` with sample queries
3. Check `V_DEBUG_ROUTING` view for routing decisions
4. Verify metrics in `V_ROUTING_METRICS`

---

**Status**: All critical bugs fixed ✅  
**Ready for Deployment**: Yes ✅  
**Script to Use**: `setup_flattened.sql`
