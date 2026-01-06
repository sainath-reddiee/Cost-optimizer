-- ============================================================================
-- Snowflake Native App: Intelligent Query Router (IQR)
-- Stored Procedure: SP_EVALUATE_ROUTING_RULES
-- ============================================================================
-- Implements 6 deterministic routing rules in order:
-- 1. Dataset Size (> 500 MB → Snowflake)
-- 2. Window Functions (detected → Snowflake)
-- 3. Large Joins (> 100 MB → Snowflake)
-- 4. Read-Only Enforcement (mutations → Snowflake)
-- 5. Complex Operations (recursion/complex agg → Snowflake)
-- 6. Uncertainty Fallback (incomplete metadata → Snowflake)
--
-- Rules are evaluated in order; first match stops evaluation (early exit).
-- Same input always produces same output (deterministic).
-- ============================================================================

CREATE OR REPLACE PROCEDURE SP_EVALUATE_ROUTING_RULES(metadata OBJECT)
RETURNS OBJECT
LANGUAGE PYTHON
RUNTIME_VERSION = '3.9'
PACKAGES = ('snowflake-snowpark-python==1.13.0')
EXECUTE AS OWNER
AS
$$
import snowflake.snowpark as snowpark

def main(session: snowpark.Session, metadata: dict) -> dict:
    """
    Evaluate 6 routing rules in deterministic order.
    
    Args:
        session: Snowpark session
        metadata: Query metadata from analysis + table stats
    
    Returns:
        dict: Routing decision with engine, confidence, reason, rule evaluations
    """
    
    # Get configuration (hardcoded for v1, configurable in v1.1)
    config = get_config(session)
    
    # Track rule evaluations for logging
    rule_evaluations = []
    
    # ========================================================================
    # RULE 1: Dataset Size
    # ========================================================================
    dataset_size_mb = metadata.get('total_dataset_size_mb', 0)
    dataset_threshold_mb = config['dataset_size_threshold_mb']
    
    if dataset_size_mb > dataset_threshold_mb:
        rule_evaluations.append({
            'rule_id': 1,
            'rule_name': 'Dataset Size',
            'passed': False,
            'reason': f'Dataset {dataset_size_mb}MB exceeds {dataset_threshold_mb}MB threshold'
        })
        
        return create_decision(
            target_engine='SNOWFLAKE',
            confidence=100,
            reason=f'Dataset {dataset_size_mb}MB exceeds {dataset_threshold_mb}MB limit',
            rule_evaluations=rule_evaluations
        )
    
    rule_evaluations.append({
        'rule_id': 1,
        'rule_name': 'Dataset Size',
        'passed': True,
        'reason': f'Dataset {dataset_size_mb}MB < {dataset_threshold_mb}MB threshold'
    })
    
    # ========================================================================
    # RULE 2: Window Functions
    # ========================================================================
    has_window = metadata.get('operations', {}).get('has_window_function', False)
    
    if has_window:
        rule_evaluations.append({
            'rule_id': 2,
            'rule_name': 'Window Functions',
            'passed': False,
            'reason': 'Window functions detected (not supported in DuckDB execution)'
        })
        
        return create_decision(
            target_engine='SNOWFLAKE',
            confidence=100,
            reason='Window functions not supported in DuckDB execution',
            rule_evaluations=rule_evaluations
        )
    
    rule_evaluations.append({
        'rule_id': 2,
        'rule_name': 'Window Functions',
        'passed': True,
        'reason': 'No window functions detected'
    })
    
    # ========================================================================
    # RULE 3: Large Joins
    # ========================================================================
    # Check if any table in join is > 100 MB
    tables = metadata.get('tables', [])
    has_join = metadata.get('operations', {}).get('has_join', False)
    large_join_threshold_mb = config['large_join_threshold_mb']
    
    if has_join:
        largest_table_mb = max((t.get('size_mb', 0) for t in tables), default=0)
        
        if largest_table_mb > large_join_threshold_mb:
            rule_evaluations.append({
                'rule_id': 3,
                'rule_name': 'Large Joins',
                'passed': False,
                'reason': f'Large join detected: largest table {largest_table_mb}MB > {large_join_threshold_mb}MB'
            })
            
            return create_decision(
                target_engine='SNOWFLAKE',
                confidence=100,
                reason=f'Large join detected (largest table: {largest_table_mb}MB)',
                rule_evaluations=rule_evaluations
            )
    
    rule_evaluations.append({
        'rule_id': 3,
        'rule_name': 'Large Joins',
        'passed': True,
        'reason': 'No large joins detected' if has_join else 'No joins in query'
    })
    
    # ========================================================================
    # RULE 4: Read-Only Enforcement
    # ========================================================================
    has_mutation = metadata.get('operations', {}).get('has_mutation', False)
    
    if has_mutation:
        rule_evaluations.append({
            'rule_id': 4,
            'rule_name': 'Read-Only Enforcement',
            'passed': False,
            'reason': 'Mutation operation detected (INSERT/UPDATE/DELETE/MERGE)'
        })
        
        return create_decision(
            target_engine='SNOWFLAKE',
            confidence=100,
            reason='Mutation operations not supported in DuckDB execution',
            rule_evaluations=rule_evaluations
        )
    
    rule_evaluations.append({
        'rule_id': 4,
        'rule_name': 'Read-Only Enforcement',
        'passed': True,
        'reason': 'Query is read-only (SELECT)'
    })
    
    # ========================================================================
    # RULE 5: Complex Operations
    # ========================================================================
    has_recursion = metadata.get('operations', {}).get('has_recursion', False)
    has_complex_agg = metadata.get('operations', {}).get('has_complex_aggregation', False)
    
    if has_recursion or has_complex_agg:
        reason_parts = []
        if has_recursion:
            reason_parts.append('recursive CTE')
        if has_complex_agg:
            reason_parts.append('complex aggregation')
        
        rule_evaluations.append({
            'rule_id': 5,
            'rule_name': 'Complex Operations',
            'passed': False,
            'reason': f'Complex operation detected: {", ".join(reason_parts)}'
        })
        
        return create_decision(
            target_engine='SNOWFLAKE',
            confidence=95,  # Slightly lower confidence (conservative)
            reason=f'Complex query structure: {", ".join(reason_parts)}',
            rule_evaluations=rule_evaluations
        )
    
    rule_evaluations.append({
        'rule_id': 5,
        'rule_name': 'Complex Operations',
        'passed': True,
        'reason': 'No complex operations detected'
    })
    
    # ========================================================================
    # RULE 6: Uncertainty Fallback
    # ========================================================================
    conservative_estimate = metadata.get('conservative_estimate', False)
    metadata_incomplete = any(
        t.get('source') == 'ESTIMATE' for t in tables
    )
    
    if conservative_estimate or metadata_incomplete:
        rule_evaluations.append({
            'rule_id': 6,
            'rule_name': 'Uncertainty Fallback',
            'passed': False,
            'reason': 'Could not fully validate query safety (incomplete metadata)'
        })
        
        return create_decision(
            target_engine='SNOWFLAKE',
            confidence=75,  # Lower confidence (uncertainty)
            reason='Could not fully validate query safety; routing to Snowflake',
            rule_evaluations=rule_evaluations
        )
    
    rule_evaluations.append({
        'rule_id': 6,
        'rule_name': 'Uncertainty Fallback',
        'passed': True,
        'reason': 'All metadata collected successfully'
    })
    
    # ========================================================================
    # ALL RULES PASSED: Route to DuckDB
    # ========================================================================
    return create_decision(
        target_engine='DUCKDB',
        confidence=90,  # Default approval confidence
        reason=f'Query qualifies: {dataset_size_mb}MB dataset, no windows/large joins, read-only',
        rule_evaluations=rule_evaluations
    )

def get_config(session: snowpark.Session) -> dict:
    """Get configuration parameters (hardcoded for v1)."""
    
    # In v1, these are hardcoded
    # In v1.1+, these will be loaded from T_CONFIG table
    return {
        'dataset_size_threshold_mb': 500,
        'large_join_threshold_mb': 100,
        'window_functions': 'reject',
        'mutations': 'reject',
        'complex_operations': 'reject_with_confidence_95'
    }

def create_decision(target_engine: str, confidence: int, reason: str, 
                   rule_evaluations: list) -> dict:
    """Helper to create consistent routing decision object."""
    
    return {
        'target_engine': target_engine,
        'confidence': confidence,
        'reason': reason,
        'rule_evaluations': rule_evaluations,
        'fallback_plan': 'SNOWFLAKE'  # Always fallback to Snowflake
    }

# Entry point
return main(session, metadata)
$$;

COMMENT ON PROCEDURE SP_EVALUATE_ROUTING_RULES IS 
  'Evaluates 6 deterministic routing rules in order. Returns routing decision with confidence and reasoning.';

-- Grant execute permission
GRANT USAGE ON PROCEDURE SP_EVALUATE_ROUTING_RULES(OBJECT) TO ROLE IQR_USER_ROLE;
GRANT USAGE ON PROCEDURE SP_EVALUATE_ROUTING_RULES(OBJECT) TO ROLE IQR_ADMIN_ROLE;
