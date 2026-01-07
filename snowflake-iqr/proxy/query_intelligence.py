"""
IQR Proxy - AI-Powered Query Intelligence
Semantic understanding, predictive caching, and automatic optimization
"""
import re
from typing import Dict, List, Any, Optional, Tuple
from datetime import datetime, timedelta
from collections import defaultdict, Counter
import hashlib

class QueryIntelligence:
    """AI-powered query analysis and optimization"""
    
    def __init__(self):
        # Semantic understanding
        self.urgent_keywords = [
            'urgent', 'asap', 'immediately', 'critical', 'emergency',
            'now', 'today', 'breaking', 'alert', 'priority'
        ]
        self.exploratory_keywords = [
            'explore', 'investigate', 'analyze', 'check', 'look',
            'test', 'try', 'experiment', 'sample', 'preview'
        ]
        self.business_contexts = {
            'sales': ['revenue', 'sales', 'orders', 'customers', 'deals'],
            'finance': ['budget', 'cost', 'expense', 'profit', 'financial'],
            'marketing': ['campaign', 'clicks', 'conversion', 'leads', 'engagement'],
            'operations': ['inventory', 'supply', 'logistics', 'warehouse', 'shipping']
        }
        
        # Query pattern learning
        self.query_history = defaultdict(list)  # user -> [queries]
        self.query_sequences = defaultdict(list)  # user -> [query_sequence]
        self.time_patterns = defaultdict(Counter)  # hour -> query_count
        
        # Cache warming
        self.cache_predictions = {}
        self.daily_patterns = defaultdict(list)  # day_of_week -> [queries]
        
    # =========================================================================
    # 1. SEMANTIC QUERY UNDERSTANDING
    # =========================================================================
    
    def understand_intent(self, sql: str, user: str = None) -> Dict[str, Any]:
        """
        Analyze query to understand user intent
        
        Returns:
            - urgency_level: 0-10 (10 = most urgent)
            - intent: exploratory, reporting, analytical, operational
            - business_context: sales, finance, marketing, operations
            - confidence: 0-100
        """
        sql_lower = sql.lower()
        
        # Detect urgency
        urgency_score = 0
        for keyword in self.urgent_keywords:
            if keyword in sql_lower:
                urgency_score += 2
        
        # Check for time constraints in comments
        if 'deadline' in sql_lower or 'by today' in sql_lower:
            urgency_score += 3
        
        urgency_level = min(urgency_score, 10)
        
        # Detect intent
        intent = self._classify_intent(sql_lower)
        
        # Detect business context
        business_context = self._detect_business_context(sql_lower)
        
        # Detect if it's a dashboard query
        is_dashboard = self._is_dashboard_query(sql, user)
        
        return {
            'urgency_level': urgency_level,
            'intent': intent,
            'business_context': business_context,
            'is_dashboard': is_dashboard,
            'confidence': 85,
            'reasoning': self._explain_understanding(urgency_level, intent, business_context)
        }
    
    def _classify_intent(self, sql_lower: str) -> str:
        """Classify query intent"""
        # Exploratory: LIMIT, sampling, ad-hoc
        if any(kw in sql_lower for kw in self.exploratory_keywords):
            return 'exploratory'
        if 'limit' in sql_lower and ('10' in sql_lower or '100' in sql_lower):
            return 'exploratory'
        
        # Operational: INSERT, UPDATE, DELETE
        if any(kw in sql_lower for kw in ['insert', 'update', 'delete', 'merge']):
            return 'operational'
        
        # Reporting: Aggregations, GROUP BY
        if 'group by' in sql_lower or 'sum(' in sql_lower or 'count(' in sql_lower:
            return 'reporting'
        
        # Analytical: Complex queries, window functions
        if 'over (' in sql_lower or 'partition by' in sql_lower:
            return 'analytical'
        
        return 'general'
    
    def _detect_business_context(self, sql_lower: str) -> str:
        """Detect business domain from query"""
        scores = {}
        for context, keywords in self.business_contexts.items():
            score = sum(1 for kw in keywords if kw in sql_lower)
            if score > 0:
                scores[context] = score
        
        if scores:
            return max(scores, key=scores.get)
        return 'general'
    
    def _is_dashboard_query(self, sql: str, user: str) -> bool:
        """Detect if query is from a dashboard"""
        if not user:
            return False
        
        # Check if this exact query was run recently by this user
        query_hash = self._hash_query(sql)
        recent_queries = self.query_history.get(user, [])
        
        # Count occurrences in last hour
        one_hour_ago = datetime.now() - timedelta(hours=1)
        recent_count = sum(
            1 for q in recent_queries
            if q['hash'] == query_hash and q['timestamp'] > one_hour_ago
        )
        
        return recent_count >= 3  # 3+ times in an hour = dashboard
    
    def _explain_understanding(self, urgency: int, intent: str, context: str) -> str:
        """Generate human-readable explanation"""
        parts = []
        
        if urgency > 5:
            parts.append(f"High urgency detected (level {urgency}/10)")
        
        parts.append(f"Intent: {intent}")
        
        if context != 'general':
            parts.append(f"Business context: {context}")
        
        return "; ".join(parts)
    
    # =========================================================================
    # 2. PREDICTIVE QUERY CACHING
    # =========================================================================
    
    def predict_next_queries(self, user: str, current_time: datetime = None) -> List[str]:
        """
        Predict what queries user will run next
        
        Returns:
            List of SQL queries to pre-cache
        """
        if current_time is None:
            current_time = datetime.now()
        
        predictions = []
        
        # Pattern 1: Sequential queries (user often runs A then B)
        sequence_predictions = self._predict_from_sequences(user)
        predictions.extend(sequence_predictions)
        
        # Pattern 2: Time-based patterns (Monday 9am = weekly report)
        time_predictions = self._predict_from_time_patterns(current_time)
        predictions.extend(time_predictions)
        
        # Pattern 3: Day-of-week patterns
        day_predictions = self._predict_from_day_patterns(current_time)
        predictions.extend(day_predictions)
        
        return predictions[:5]  # Top 5 predictions
    
    def _predict_from_sequences(self, user: str) -> List[str]:
        """Predict based on query sequences"""
        sequences = self.query_sequences.get(user, [])
        if len(sequences) < 2:
            return []
        
        # Find most common sequence patterns
        # (Simplified - would use Markov chains in production)
        last_query = sequences[-1] if sequences else None
        if not last_query:
            return []
        
        # Find what usually comes after last_query
        next_queries = []
        for i in range(len(sequences) - 1):
            if sequences[i] == last_query:
                next_queries.append(sequences[i + 1])
        
        if next_queries:
            # Return most common next query
            most_common = Counter(next_queries).most_common(1)[0][0]
            return [most_common]
        
        return []
    
    def _predict_from_time_patterns(self, current_time: datetime) -> List[str]:
        """Predict based on time of day"""
        hour = current_time.hour
        
        # Get queries commonly run at this hour
        common_queries = self.time_patterns.get(hour, Counter())
        
        if common_queries:
            # Return top 2 most common queries for this hour
            return [q for q, _ in common_queries.most_common(2)]
        
        return []
    
    def _predict_from_day_patterns(self, current_time: datetime) -> List[str]:
        """Predict based on day of week"""
        day_of_week = current_time.strftime('%A')
        
        # Get queries commonly run on this day
        day_queries = self.daily_patterns.get(day_of_week, [])
        
        if day_queries:
            # Return most recent pattern
            return day_queries[-2:] if len(day_queries) >= 2 else day_queries
        
        return []
    
    def should_warm_cache(self, current_time: datetime = None) -> List[Dict[str, Any]]:
        """
        Determine if cache should be warmed and what to cache
        
        Returns:
            List of queries to pre-execute and cache
        """
        if current_time is None:
            current_time = datetime.now()
        
        warm_list = []
        
        # Warm cache before business hours (8:45am)
        if current_time.hour == 8 and current_time.minute >= 45:
            # Pre-cache common morning reports
            warm_list.append({
                'reason': 'Pre-business hours warming',
                'queries': self._get_morning_reports()
            })
        
        # Warm cache before weekly patterns (Monday 8am)
        if current_time.strftime('%A') == 'Monday' and current_time.hour == 8:
            warm_list.append({
                'reason': 'Weekly report preparation',
                'queries': self._get_weekly_reports()
            })
        
        return warm_list
    
    def _get_morning_reports(self) -> List[str]:
        """Get common morning dashboard queries"""
        # Would be learned from history in production
        return [
            "SELECT * FROM DAILY_SUMMARY WHERE date = CURRENT_DATE",
            "SELECT COUNT(*) FROM ORDERS WHERE created_at >= CURRENT_DATE"
        ]
    
    def _get_weekly_reports(self) -> List[str]:
        """Get common weekly report queries"""
        return [
            "SELECT SUM(revenue) FROM SALES WHERE week = CURRENT_WEEK",
            "SELECT * FROM WEEKLY_KPI_SUMMARY"
        ]
    
    # =========================================================================
    # 3. AUTOMATIC QUERY OPTIMIZATION
    # =========================================================================
    
    def optimize_query(self, sql: str) -> Tuple[str, List[str]]:
        """
        Automatically optimize query for better performance
        
        Returns:
            (optimized_sql, list_of_optimizations_applied)
        """
        optimizations = []
        optimized_sql = sql
        
        # Optimization 1: Add LIMIT if missing (prevent full table scans)
        if self._should_add_limit(sql):
            optimized_sql, added = self._add_limit(optimized_sql)
            if added:
                optimizations.append("Added LIMIT 10000 to prevent full scan")
        
        # Optimization 2: Push down filters
        optimized_sql, pushed = self._push_down_filters(optimized_sql)
        if pushed:
            optimizations.append("Pushed filters closer to table scan")
        
        # Optimization 3: Suggest column pruning
        if 'select *' in sql.lower():
            optimizations.append("WARNING: SELECT * detected - consider selecting specific columns")
        
        # Optimization 4: Rewrite subqueries as JOINs (simple cases)
        optimized_sql, rewritten = self._rewrite_subquery_as_join(optimized_sql)
        if rewritten:
            optimizations.append("Rewrote correlated subquery as JOIN")
        
        # Optimization 5: Add query hints for common patterns
        optimized_sql, hinted = self._add_query_hints(optimized_sql)
        if hinted:
            optimizations.append("Added query optimization hints")
        
        return optimized_sql, optimizations
    
    def _should_add_limit(self, sql: str) -> bool:
        """Check if query should have a LIMIT"""
        sql_lower = sql.lower()
        
        # Don't add LIMIT if:
        # - Already has LIMIT
        # - Is an aggregation (GROUP BY, COUNT, SUM)
        # - Is a mutation (INSERT, UPDATE, DELETE)
        
        if 'limit' in sql_lower:
            return False
        if any(kw in sql_lower for kw in ['group by', 'count(', 'sum(', 'avg(']):
            return False
        if any(kw in sql_lower for kw in ['insert', 'update', 'delete', 'merge']):
            return False
        
        return True
    
    def _add_limit(self, sql: str) -> Tuple[str, bool]:
        """Add LIMIT clause to query"""
        # Simple implementation - would be more sophisticated in production
        if ';' in sql:
            sql = sql.replace(';', ' LIMIT 10000;')
        else:
            sql = sql.strip() + ' LIMIT 10000'
        return sql, True
    
    def _push_down_filters(self, sql: str) -> Tuple[str, bool]:
        """Push WHERE filters closer to table scans"""
        # Simplified - would use SQL parser in production
        # This is a placeholder for demonstration
        return sql, False
    
    def _rewrite_subquery_as_join(self, sql: str) -> Tuple[str, bool]:
        """Rewrite correlated subqueries as JOINs"""
        # Simplified - would use SQL parser in production
        return sql, False
    
    def _add_query_hints(self, sql: str) -> Tuple[str, bool]:
        """Add Snowflake query hints"""
        # Example: Add result caching hint for repeated queries
        sql_lower = sql.lower()
        
        if 'select' in sql_lower and '/*' not in sql_lower:
            # Add result cache hint
            sql = sql.replace('SELECT', 'SELECT /*+ RESULT_CACHE */', 1)
            return sql, True
        
        return sql, False
    
    # =========================================================================
    # LEARNING & TRACKING
    # =========================================================================
    
    def record_query(self, user: str, sql: str, timestamp: datetime = None):
        """Record query for pattern learning"""
        if timestamp is None:
            timestamp = datetime.now()
        
        query_hash = self._hash_query(sql)
        
        # Record in history
        self.query_history[user].append({
            'hash': query_hash,
            'sql': sql,
            'timestamp': timestamp
        })
        
        # Record in sequences
        self.query_sequences[user].append(query_hash)
        
        # Record time pattern
        hour = timestamp.hour
        self.time_patterns[hour][query_hash] += 1
        
        # Record day pattern
        day = timestamp.strftime('%A')
        self.daily_patterns[day].append(query_hash)
        
        # Limit history size
        if len(self.query_history[user]) > 1000:
            self.query_history[user] = self.query_history[user][-1000:]
        if len(self.query_sequences[user]) > 1000:
            self.query_sequences[user] = self.query_sequences[user][-1000:]
    
    def _hash_query(self, sql: str) -> str:
        """Create normalized hash of query"""
        # Normalize: remove whitespace, lowercase, remove literals
        normalized = re.sub(r'\s+', ' ', sql.lower().strip())
        normalized = re.sub(r"'[^']*'", "'?'", normalized)  # Replace string literals
        normalized = re.sub(r'\b\d+\b', '?', normalized)  # Replace numbers
        return hashlib.md5(normalized.encode()).hexdigest()[:16]
