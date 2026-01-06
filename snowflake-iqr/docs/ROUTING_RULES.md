# IQR Routing Rules Reference

## Overview

The Intelligent Query Router uses 6 deterministic routing rules evaluated in order. The first rule that fails stops evaluation and routes the query to Snowflake.

## Rule Evaluation Flow

```
Query → Rule 1 → Rule 2 → Rule 3 → Rule 4 → Rule 5 → Rule 6 → DuckDB
         ↓        ↓        ↓        ↓        ↓        ↓
      Snowflake Snowflake Snowflake Snowflake Snowflake Snowflake
```

## Rule 1: Dataset Size

**Purpose**: Prevent OOM errors by limiting dataset size

**Condition**: `total_dataset_size_mb > 500`

**Action**: Route to Snowflake

**Confidence**: 100%

**Example**:
```sql
-- PASS (100 MB < 500 MB)
SELECT * FROM small_table;  -- 100 MB

-- FAIL (600 MB > 500 MB)
SELECT * FROM large_table;  -- 600 MB
```

**Tuning**: Adjust `routing.rules.dataset_size_mb` in config.yaml

---

## Rule 2: Window Functions

**Purpose**: DuckDB window function support is limited in v1

**Condition**: Query contains `OVER`, `ROW_NUMBER`, `RANK`, `LAG`, `LEAD`, etc.

**Action**: Route to Snowflake

**Confidence**: 100%

**Example**:
```sql
-- FAIL (window function detected)
SELECT 
  customer_id,
  amount,
  ROW_NUMBER() OVER (PARTITION BY customer_id ORDER BY date) as rn
FROM transactions;

-- PASS (no window functions)
SELECT customer_id, SUM(amount)
FROM transactions
GROUP BY customer_id;
```

**Tuning**: Not configurable in v1 (always rejects)

---

## Rule 3: Large Joins

**Purpose**: Prevent memory pressure from large join operations

**Condition**: Query contains JOIN and largest table > 100 MB

**Action**: Route to Snowflake

**Confidence**: 100%

**Example**:
```sql
-- FAIL (table2 is 150 MB > 100 MB)
SELECT *
FROM table1  -- 50 MB
JOIN table2  -- 150 MB
  ON table1.id = table2.id;

-- PASS (both tables < 100 MB)
SELECT *
FROM small_table1  -- 30 MB
JOIN small_table2  -- 40 MB
  ON small_table1.id = small_table2.id;
```

**Tuning**: Adjust `routing.rules.large_join_mb` in config.yaml

---

## Rule 4: Read-Only Enforcement

**Purpose**: DuckDB execution is read-only (no mutations)

**Condition**: Query starts with `INSERT`, `UPDATE`, `DELETE`, `MERGE`, `TRUNCATE`, `CREATE`, `ALTER`, `DROP`

**Action**: Route to Snowflake

**Confidence**: 100%

**Example**:
```sql
-- FAIL (mutation detected)
INSERT INTO table1 VALUES (1, 'test');
UPDATE table1 SET col = 'value';
DELETE FROM table1 WHERE id = 1;

-- PASS (read-only)
SELECT * FROM table1;
```

**Tuning**: Not configurable (always rejects mutations)

---

## Rule 5: Complex Operations

**Purpose**: Complex queries may have edge cases in DuckDB

**Condition**: Query contains:
- Recursive CTEs (`WITH RECURSIVE`)
- Complex aggregations (`ROLLUP`, `CUBE`, `GROUPING SETS`)
- Multiple `GROUP BY` levels
- `HAVING` clauses

**Action**: Route to Snowflake

**Confidence**: 95% (conservative, not 100% certain)

**Example**:
```sql
-- FAIL (recursive CTE)
WITH RECURSIVE hierarchy AS (
  SELECT id, parent_id FROM org_chart WHERE parent_id IS NULL
  UNION ALL
  SELECT o.id, o.parent_id FROM org_chart o
  JOIN hierarchy h ON o.parent_id = h.id
)
SELECT * FROM hierarchy;

-- FAIL (complex aggregation)
SELECT 
  region,
  product,
  SUM(sales)
FROM sales_data
GROUP BY ROLLUP(region, product);

-- PASS (simple aggregation)
SELECT region, SUM(sales)
FROM sales_data
GROUP BY region;
```

**Tuning**: Not configurable in v1

---

## Rule 6: Uncertainty Fallback

**Purpose**: Fail safe when metadata is incomplete or parsing fails

**Condition**:
- Query parsing failed
- Metadata collection timed out
- Table size unknown (estimated)

**Action**: Route to Snowflake

**Confidence**: 75% (uncertainty, conservative fallback)

**Example**:
```sql
-- FAIL (parsing error - complex nested subqueries)
SELECT * FROM (
  SELECT * FROM (
    SELECT * FROM very_complex_query
  ) WHERE ...
) WHERE ...;

-- FAIL (metadata unavailable)
SELECT * FROM external_table;  -- Size unknown
```

**Tuning**: Improve metadata collection timeout or cache hit rate

---

## All Rules Pass → DuckDB

**Condition**: All 6 rules passed

**Action**: Route to DuckDB

**Confidence**: 90% (default approval)

**Example**:
```sql
-- PASS (all rules satisfied)
SELECT 
  customer_id,
  SUM(amount) as total_amount,
  COUNT(*) as transaction_count
FROM transactions  -- 200 MB
WHERE date >= '2024-01-01'
GROUP BY customer_id;
```

---

## Determinism Guarantee

**Same query + same metadata + same user role = same routing decision**

This ensures:
- Predictable behavior
- Reproducible results
- No randomness or race conditions

---

## Viewing Rule Evaluations

```sql
-- See which rules passed/failed for your queries
SELECT 
  execution_id,
  routing_reason,
  rule_1_dataset_size_passed,
  rule_2_no_window_passed,
  rule_3_no_large_join_passed,
  rule_4_read_only_passed,
  rule_5_simple_ops_passed,
  rule_6_complete_metadata_passed
FROM V_EXECUTION_LOG
ORDER BY created_at DESC
LIMIT 10;

-- (Admin) See rule effectiveness
SELECT * FROM V_ROUTING_RULE_EFFECTIVENESS;
```

---

## Future Enhancements (v1.1+)

- Configurable rule order
- Per-user rule overrides
- ML-based confidence scoring
- Query pattern learning
