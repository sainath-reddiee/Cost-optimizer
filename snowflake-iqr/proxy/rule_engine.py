"""
IQR Proxy Server - Advanced Rule Engine
Evaluates routing rules with priorities, conditions, and actions
"""
import yaml
from typing import Dict, List, Any, Optional
from datetime import datetime, time
import re

class RuleEngine:
    def __init__(self, rules_file: str = "routing_rules.yaml"):
        """Initialize rule engine with configuration file"""
        with open(rules_file, 'r') as f:
            config = yaml.safe_load(f)
        
        self.rules = sorted(config['rules'], key=lambda x: x['priority'])
        self.settings = config.get('settings', {})
        self.user_profiles = {}  # Learned user patterns
        self.department_budgets = {}  # Budget tracking
        self.query_cache = {}  # Query pattern cache
    
    def evaluate_rules(self, context: Dict[str, Any]) -> Dict[str, Any]:
        """
        Evaluate all rules in priority order and return routing decision
        
        Args:
            context: Dictionary containing query metadata:
                - sql: SQL query string
                - user: username
                - user_role: user role
                - department: user department
                - query_size_mb: estimated dataset size
                - tables: list of tables
                - operations: detected operations
                - timestamp: query timestamp
                - source_tool: BI tool name (if any)
                - deadline_seconds: query deadline (if any)
        
        Returns:
            Routing decision with engine, reason, and metadata
        """
        # Enrich context with computed values
        enriched_context = self._enrich_context(context)
        
        # Evaluate rules in priority order
        for rule in self.rules:
            if not rule.get('enabled', True):
                continue
            
            if self._evaluate_conditions(rule['conditions'], enriched_context):
                # Rule matched!
                action = rule['action']
                return {
                    'target_engine': action['engine'],
                    'routing_reason': action.get('reason', rule['description']),
                    'rule_name': rule['name'],
                    'warehouse_size': action.get('warehouse', 'X-SMALL'),
                    'cache_ttl': action.get('cache_ttl_seconds'),
                    'defer_until': action.get('defer_until'),
                    'require_approval': action.get('require_approval', False),
                    'enable_quality_checks': action.get('enable_quality_checks', False),
                    'notify': action.get('notify'),
                    'confidence': 100,
                    'estimated_credit_saved': '0.0000'
                }
        
        # No rules matched - should not happen with ultimate_fallback
        return {
            'target_engine': 'SNOWFLAKE',
            'routing_reason': 'No matching rules - defaulting to Snowflake',
            'confidence': 50
        }
    
    def _enrich_context(self, context: Dict[str, Any]) -> Dict[str, Any]:
        """Add computed values to context"""
        enriched = context.copy()
        
        # Time-based enrichment
        now = datetime.now()
        enriched['time_of_day'] = now.strftime('%H:%M')
        enriched['day_of_week'] = now.strftime('%A')
        enriched['hour'] = now.hour
        enriched['is_business_hours'] = self._is_business_hours(now)
        
        # User profile enrichment
        user = context.get('user', 'unknown')
        if user in self.user_profiles:
            profile = self.user_profiles[user]
            enriched['user_avg_query_size_mb'] = profile.get('avg_query_size_mb', 0)
            enriched['user_query_count'] = profile.get('query_count', 0)
        else:
            enriched['user_avg_query_size_mb'] = 0
            enriched['user_query_count'] = 0
        
        # Department budget enrichment
        department = context.get('department', 'unknown')
        if department in self.department_budgets:
            budget_info = self.department_budgets[department]
            enriched['department_monthly_spend'] = budget_info.get('monthly_spend', 0)
            enriched['department_budget'] = budget_info.get('budget_limit', 1000)
        else:
            enriched['department_monthly_spend'] = 0
            enriched['department_budget'] = 1000
        
        # Query pattern enrichment
        query_hash = self._hash_query(context.get('sql', ''))
        if query_hash in self.query_cache:
            pattern = self.query_cache[query_hash]
            enriched['query_frequency_per_hour'] = pattern.get('frequency_per_hour', 0)
            enriched['query_similarity_percent'] = 100
            enriched['cache_age_minutes'] = pattern.get('cache_age_minutes', 999)
        else:
            enriched['query_frequency_per_hour'] = 0
            enriched['query_similarity_percent'] = 0
            enriched['cache_age_minutes'] = 999
        
        # ML predictions (placeholder - will implement actual ML later)
        enriched['ml_predicted_cost_usd'] = self._predict_cost_ml(context)
        enriched['ml_failure_probability'] = self._predict_failure_ml(context)
        
        # Warehouse state (placeholder - would query Snowflake API)
        enriched['warehouse_state'] = 'SUSPENDED'  # TODO: Get actual state
        
        # Estimated cost
        enriched['estimated_cost_usd'] = self._estimate_cost(context)
        
        # Expected duration
        enriched['expected_duration_seconds'] = self._estimate_duration(context)
        
        return enriched
    
    def _evaluate_conditions(self, conditions: Dict[str, Any], context: Dict[str, Any]) -> bool:
        """Evaluate if all conditions match"""
        if not conditions:
            return True  # Empty conditions = always match
        
        for key, expected_value in conditions.items():
            actual_value = context.get(key)
            
            if not self._condition_matches(actual_value, expected_value):
                return False
        
        return True
    
    def _condition_matches(self, actual: Any, expected: Any) -> bool:
        """Check if actual value matches expected condition"""
        if expected is None:
            return actual is None
        
        # Handle list membership
        if isinstance(expected, list):
            return actual in expected
        
        # Handle string comparisons with operators
        if isinstance(expected, str) and any(op in expected for op in ['>', '<', '>=', '<=', '!=']):
            return self._evaluate_comparison(actual, expected)
        
        # Handle time ranges (e.g., "09:00-17:00")
        if isinstance(expected, str) and '-' in expected and ':' in expected:
            return self._in_time_range(actual, expected)
        
        # Handle day ranges (e.g., "Monday-Friday")
        if isinstance(expected, str) and '-' in expected and any(day in expected for day in ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday']):
            return self._in_day_range(actual, expected)
        
        # Direct equality
        return actual == expected
    
    def _evaluate_comparison(self, actual: Any, expression: str) -> bool:
        """Evaluate comparison expressions like '> 5.00' or '< 100'"""
        try:
            if '>' in expression:
                threshold = float(expression.replace('>', '').strip())
                return float(actual) > threshold
            elif '<' in expression:
                threshold = float(expression.replace('<', '').strip())
                return float(actual) < threshold
            elif '>=' in expression:
                threshold = float(expression.replace('>=', '').strip())
                return float(actual) >= threshold
            elif '<=' in expression:
                threshold = float(expression.replace('<=', '').strip())
                return float(actual) <= threshold
            elif '!=' in expression:
                threshold = float(expression.replace('!=', '').strip())
                return float(actual) != threshold
        except (ValueError, TypeError):
            return False
        return False
    
    def _in_time_range(self, current_time: str, time_range: str) -> bool:
        """Check if current time is within range (e.g., '09:00-17:00')"""
        try:
            start_str, end_str = time_range.split('-')
            start = datetime.strptime(start_str.strip(), '%H:%M').time()
            end = datetime.strptime(end_str.strip(), '%H:%M').time()
            current = datetime.strptime(current_time, '%H:%M').time()
            return start <= current <= end
        except:
            return False
    
    def _in_day_range(self, current_day: str, day_range: str) -> bool:
        """Check if current day is within range (e.g., 'Monday-Friday')"""
        days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday']
        try:
            start_day, end_day = day_range.split('-')
            start_idx = days.index(start_day.strip())
            end_idx = days.index(end_day.strip())
            current_idx = days.index(current_day)
            return start_idx <= current_idx <= end_idx
        except:
            return False
    
    def _is_business_hours(self, dt: datetime) -> bool:
        """Check if datetime is during business hours"""
        return (dt.weekday() < 5 and  # Monday-Friday
                time(9, 0) <= dt.time() <= time(17, 0))
    
    def _hash_query(self, sql: str) -> str:
        """Create hash of query for pattern matching"""
        import hashlib
        # Normalize query (remove whitespace, lowercase)
        normalized = re.sub(r'\s+', ' ', sql.lower().strip())
        return hashlib.md5(normalized.encode()).hexdigest()
    
    def _predict_cost_ml(self, context: Dict[str, Any]) -> float:
        """ML-based cost prediction (placeholder)"""
        # Simple heuristic for now - will add actual ML model later
        size_mb = context.get('query_size_mb', 0)
        has_join = context.get('operations', {}).get('has_join', False)
        has_window = context.get('operations', {}).get('has_window_function', False)
        
        base_cost = size_mb * 0.0002
        if has_join:
            base_cost *= 1.5
        if has_window:
            base_cost *= 2.0
        
        return base_cost
    
    def _predict_failure_ml(self, context: Dict[str, Any]) -> float:
        """ML-based failure prediction (placeholder)"""
        # Simple heuristic - will add actual ML model later
        operations = context.get('operations', {})
        
        failure_prob = 0.0
        if operations.get('has_window_function'):
            failure_prob += 0.3
        if operations.get('has_recursion'):
            failure_prob += 0.5
        if context.get('query_size_mb', 0) > 1000:
            failure_prob += 0.2
        
        return min(failure_prob, 1.0)
    
    def _estimate_cost(self, context: Dict[str, Any]) -> float:
        """Estimate query cost in USD"""
        size_mb = context.get('query_size_mb', 0)
        return size_mb * 0.0002  # Simple estimation
    
    def _estimate_duration(self, context: Dict[str, Any]) -> float:
        """Estimate query duration in seconds"""
        size_mb = context.get('query_size_mb', 0)
        return max(1.0, size_mb / 100)  # Rough estimate: 100MB/sec
    
    def update_user_profile(self, user: str, query_size_mb: float):
        """Update learned user profile"""
        if user not in self.user_profiles:
            self.user_profiles[user] = {
                'query_count': 0,
                'total_size_mb': 0,
                'avg_query_size_mb': 0
            }
        
        profile = self.user_profiles[user]
        profile['query_count'] += 1
        profile['total_size_mb'] += query_size_mb
        profile['avg_query_size_mb'] = profile['total_size_mb'] / profile['query_count']
    
    def update_department_budget(self, department: str, cost_usd: float):
        """Update department budget tracking"""
        if department not in self.department_budgets:
            self.department_budgets[department] = {
                'monthly_spend': 0,
                'budget_limit': 1000  # Default $1000/month
            }
        
        self.department_budgets[department]['monthly_spend'] += cost_usd
    
    def update_query_pattern(self, sql: str):
        """Update query pattern cache"""
        query_hash = self._hash_query(sql)
        
        if query_hash not in self.query_cache:
            self.query_cache[query_hash] = {
                'count': 0,
                'last_seen': datetime.now(),
                'frequency_per_hour': 0,
                'cache_age_minutes': 0
            }
        
        pattern = self.query_cache[query_hash]
        pattern['count'] += 1
        
        # Calculate frequency
        time_diff = (datetime.now() - pattern['last_seen']).total_seconds() / 3600
        if time_diff > 0:
            pattern['frequency_per_hour'] = pattern['count'] / max(time_diff, 1)
        
        pattern['last_seen'] = datetime.now()
        pattern['cache_age_minutes'] = 0
