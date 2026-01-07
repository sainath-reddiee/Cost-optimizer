# Project Cleanup - Archive Legacy Files

This folder contains the original stored procedure implementation that has been replaced by the proxy server architecture.

## Why These Files Are Archived

The IQR project has migrated from:
- **Old:** Snowflake Stored Procedures (Python in Snowflake)
- **New:** FastAPI Proxy Server (External service)

## Archived Files

### Stored Procedures
- `sp_route_query.sql` - Original routing logic (now in `proxy/router_advanced.py`)
- `sp_route_query_debug.sql` - Debug version
- Various test/fix scripts

### Why We Migrated

**Problems with Stored Procedures:**
- ❌ Wakes up Snowflake warehouse for every query
- ❌ Can't intercept queries before they hit Snowflake
- ❌ Limited to Snowflake's Python environment
- ❌ Harder to integrate AI/ML features
- ❌ No external caching possible

**Benefits of Proxy Architecture:**
- ✅ Intercepts queries BEFORE warehouse wake-up
- ✅ Can route to DuckDB (zero cost)
- ✅ Full Python ecosystem available
- ✅ AI-powered intelligence
- ✅ Better monitoring and control

## What to Do With These Files

**Keep them for:**
- Historical reference
- Understanding original logic
- Rollback if needed (unlikely)

**Don't use them for:**
- New development
- Production deployment
- Testing

## Current Architecture

All functionality has been ported to:
- `proxy/main_integrated.py` - Main application
- `proxy/router_advanced.py` - Routing logic
- `proxy/rule_engine.py` - Rule evaluation
- `proxy/query_intelligence.py` - AI features

## Migration Complete ✅

The proxy server is now the production system.
