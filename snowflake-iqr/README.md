# Snowflake Native App: Intelligent Query Router (IQR)

## Overview

The Intelligent Query Router (IQR) is a Snowflake Native App that automatically routes queries between DuckDB (for small, fast analytical queries) and Snowflake (for complex queries), optimizing costs while maintaining performance and reliability.

## Architecture

```
┌─────────────────────────────────────────────────────────────────────┐
│                     USER APPLICATION LAYER                          │
│              (Snowflake IDE / dbt / BI Tool / SDK)                  │
└────────────────────────────┬────────────────────────────────────────┘
                             │ SQL Query
                             ▼
┌─────────────────────────────────────────────────────────────────────┐
│              SNOWFLAKE NATIVE APP (CONTROL PLANE)                   │
│  ┌──────────────────────────────────────────────────────────────┐  │
│  │  Query Interception Layer (SP_ROUTE_QUERY)                   │  │
│  │  - Parse incoming SQL                                        │  │
│  │  - Validate user permissions                                 │  │
│  │  - Pass query + metadata to routing engine                   │  │
│  └────────────────┬─────────────────────────────────────────────┘  │
└────────────────────────────┬────────────────────────────────────────┘
                             │ Routable Request
                             ▼
┌─────────────────────────────────────────────────────────────────────┐
│              ROUTING ENGINE (DECISION PLANE)                        │
│  - Metadata Collector (table sizes, query analysis)                 │
│  - 6 Deterministic Routing Rules                                    │
│  - Confidence Scoring (0-100%)                                      │
│  - Output: (ENGINE, CONFIDENCE, REASON)                             │
└────────────────────────────┬────────────────────────────────────────┘
                             │ Route: DUCKDB | SNOWFLAKE
                    ┌────────┴────────┐
                    ▼                 ▼
        ┌─────────────────────┐  ┌──────────────────┐
        │  DUCKDB EXECUTOR    │  │ SNOWFLAKE EXEC   │
        │  (EXECUTION PLANE)  │  │ (STANDARD PATH)  │
        └─────────────────────┘  └──────────────────┘
```

## Key Features

### 🎯 Intelligent Routing
- **6 Deterministic Rules**: Dataset size, window functions, large joins, read-only enforcement, complex operations, uncertainty fallback
- **Confidence Scoring**: 0-100% confidence for each routing decision
- **Transparent Fallback**: Automatic failover to Snowflake if DuckDB execution fails

### 💰 Cost Optimization
- **Credit Savings Tracking**: Real-time tracking of Snowflake credits saved
- **Per-User Metrics**: Individual credit savings reports
- **Estimated vs. Actual**: Compare estimated savings with actual execution costs

### 🔒 Security & Governance
- **RBAC**: 3-tier role hierarchy (Admin, User, Viewer)
- **Row-Level Security**: Users see only their own execution history
- **PII Protection**: Query hashing (SHA256), no raw SQL stored
- **Data Isolation**: All data stays within customer's Snowflake account

### 📊 Observability
- **Execution Logs**: 30-day retention with detailed metrics
- **5 Dashboard Views**: Execution log, credit savings, routing metrics, debug, rule effectiveness
- **Real-Time Monitoring**: Track fallback rates, timeouts, cache hits

## Quick Start

### Prerequisites
- Snowflake account with Native App privileges
- Snowpark Container Services enabled
- Appropriate warehouses and compute resources

### Installation

1. **Deploy the Native App**
   ```sql
   -- Run the setup script
   !source setup.sql
   ```

2. **Configure Roles**
   ```sql
   -- Grant roles to users
   GRANT ROLE IQR_USER_ROLE TO USER your_username;
   ```

3. **Execute Your First Query**
   ```sql
   -- Route a query through IQR
   CALL IQR_APP.APP.SP_ROUTE_QUERY(
     'SELECT customer_id, SUM(amount) FROM transactions GROUP BY customer_id',
     CURRENT_ROLE()
   );
   ```

### Configuration

Edit `config/iqr_config.yaml` to customize:
- Routing thresholds (dataset size, join size)
- DuckDB settings (timeout, memory, CPU)
- Logging retention
- Monitoring alerts

See [CONFIGURATION.md](docs/CONFIGURATION.md) for details.

## Project Structure

```
snowflake-iqr/
├── app/
│   └── manifest.yml              # Native App manifest
├── config/
│   └── iqr_config.yaml           # Runtime configuration
├── schema/
│   ├── tables.sql                # Core tables (logs, metrics, cache)
│   └── views.sql                 # RBAC views
├── stored-procedures/
│   ├── sp_route_query.sql        # Main entry point
│   ├── sp_analyze_query.sql      # Query analysis
│   ├── sp_get_table_stats.sql    # Metadata collection
│   ├── sp_evaluate_routing_rules.sql  # Routing logic
│   ├── sp_execute_duckdb.sql     # DuckDB container wrapper
│   ├── sp_log_execution.sql      # Execution logging
│   ├── sp_refresh_metadata_cache.sql  # Cache management
│   └── sp_get_config.sql         # Config retrieval
├── user-defined-functions/
│   ├── udf_is_admin.sql          # Role checking
│   └── udf_estimate_credits.sql  # Credit estimation
├── security/
│   ├── roles.sql                 # Role definitions
│   └── grants.sql                # Permission grants
├── tasks/
│   ├── task_aggregate_metrics.sql  # Hourly metrics rollup
│   └── task_cleanup_logs.sql     # Log purging
├── container/
│   ├── duckdb_executor.py        # DuckDB execution logic
│   └── Dockerfile                # Container image spec
├── tests/
│   ├── test_routing_rules.sql    # Rule unit tests
│   ├── test_rbac.sql             # RBAC validation
│   └── sample_queries.sql        # Test queries
├── docs/
│   ├── CONFIGURATION.md          # Configuration guide
│   ├── ROUTING_RULES.md          # Routing rules reference
│   ├── TROUBLESHOOTING.md        # Common issues
│   ├── API_REFERENCE.md          # API documentation
│   └── DEPLOYMENT.md             # Deployment guide
├── setup.sql                     # Main setup script
└── README.md                     # This file
```

## Routing Rules

The IQR uses 6 deterministic rules evaluated in order:

| Rule | Condition | Action | Confidence |
|------|-----------|--------|------------|
| 1. Dataset Size | `total_size_mb > 500` | → SNOWFLAKE | 100% |
| 2. Window Functions | `has_window_function = true` | → SNOWFLAKE | 100% |
| 3. Large Joins | `largest_join_table > 100 MB` | → SNOWFLAKE | 100% |
| 4. Read-Only | `is_mutation = true` | → SNOWFLAKE | 100% |
| 5. Complex Ops | `has_recursion OR complex_agg` | → SNOWFLAKE | 95% |
| 6. Uncertainty | `metadata_incomplete = true` | → SNOWFLAKE | 75% |
| **All Pass** | (all rules passed) | → DUCKDB | 90% |

See [ROUTING_RULES.md](docs/ROUTING_RULES.md) for detailed explanations and examples.

## Observability Views

### For Users (IQR_USER_ROLE)
- **V_EXECUTION_LOG**: Your query execution history
- **V_CREDIT_SAVINGS**: Your credit savings over time

### For Viewers (IQR_VIEWER_ROLE)
- **V_ROUTING_METRICS**: System-wide aggregated metrics

### For Admins (IQR_ADMIN_ROLE)
- **V_DEBUG_ROUTING**: Detailed diagnostics and rule evaluations
- **V_ROUTING_RULE_EFFECTIVENESS**: Rule performance analysis

## Documentation

- [Configuration Guide](docs/CONFIGURATION.md) - Tuning parameters and settings
- [Routing Rules Reference](docs/ROUTING_RULES.md) - Detailed rule explanations
- [API Reference](docs/API_REFERENCE.md) - Stored procedures and UDFs
- [Troubleshooting](docs/TROUBLESHOOTING.md) - Common issues and solutions
- [Deployment Guide](docs/DEPLOYMENT.md) - Step-by-step deployment

## Testing

Run the test suite:

```sql
-- Test routing rules
!source tests/test_routing_rules.sql

-- Test RBAC
!source tests/test_rbac.sql

-- Run sample queries
!source tests/sample_queries.sql
```

## Limitations (v1.0)

- Dataset size limit: 500 MB
- Query timeout: 5 minutes
- No window function support in DuckDB
- Read-only queries only
- No incremental dbt models
- Metadata cache: 1-hour TTL

See the design document for the complete list and post-MVP roadmap.

## Support

For issues, questions, or feature requests, please refer to [TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md).

## License

Copyright © 2026. All rights reserved.
