"""
IQR Proxy - Metrics Collection
Tracks routing decisions, costs, and performance
"""
from datetime import datetime, timedelta
from collections import defaultdict, Counter
from typing import Dict, List, Any
import json

class MetricsCollector:
    """Collect and aggregate metrics for monitoring and reporting"""
    
    def __init__(self):
        self.query_log = []
        self.routing_stats = Counter()
        self.cost_savings = 0.0
        self.response_times = []
        self.cache_hits = 0
        self.cache_misses = 0
        self.errors = []
        
        # Time-series data
        self.hourly_stats = defaultdict(lambda: {
            'queries': 0,
            'duckdb': 0,
            'snowflake': 0,
            'cost_saved': 0.0
        })
    
    def record_query(self, query_data: Dict[str, Any]):
        """Record a query execution"""
        timestamp = datetime.now()
        hour_key = timestamp.strftime('%Y-%m-%d %H:00')
        
        # Add to log
        self.query_log.append({
            'timestamp': timestamp.isoformat(),
            'user': query_data.get('user'),
            'engine': query_data.get('engine'),
            'duration_ms': query_data.get('duration_ms'),
            'cost_saved': query_data.get('cost_saved', 0),
            'sql': query_data.get('sql', '')[:100]  # First 100 chars
        })
        
        # Update routing stats
        engine = query_data.get('engine', 'UNKNOWN')
        self.routing_stats[engine] += 1
        
        # Update hourly stats
        self.hourly_stats[hour_key]['queries'] += 1
        if engine == 'DUCKDB':
            self.hourly_stats[hour_key]['duckdb'] += 1
            cost_saved = query_data.get('cost_saved', 0)
            self.hourly_stats[hour_key]['cost_saved'] += cost_saved
            self.cost_savings += cost_saved
        elif engine == 'SNOWFLAKE':
            self.hourly_stats[hour_key]['snowflake'] += 1
        
        # Track response time
        if 'duration_ms' in query_data:
            self.response_times.append(query_data['duration_ms'])
        
        # Limit log size
        if len(self.query_log) > 10000:
            self.query_log = self.query_log[-10000:]
    
    def record_cache_hit(self):
        """Record cache hit"""
        self.cache_hits += 1
    
    def record_cache_miss(self):
        """Record cache miss"""
        self.cache_misses += 1
    
    def record_error(self, error_data: Dict[str, Any]):
        """Record an error"""
        self.errors.append({
            'timestamp': datetime.now().isoformat(),
            'error': str(error_data.get('error')),
            'query': error_data.get('sql', '')[:100]
        })
        
        # Limit error log
        if len(self.errors) > 1000:
            self.errors = self.errors[-1000:]
    
    def get_summary(self) -> Dict[str, Any]:
        """Get metrics summary"""
        total_queries = sum(self.routing_stats.values())
        
        return {
            'total_queries': total_queries,
            'routing_breakdown': dict(self.routing_stats),
            'duckdb_percentage': (self.routing_stats['DUCKDB'] / total_queries * 100) if total_queries > 0 else 0,
            'total_cost_saved_usd': round(self.cost_savings, 2),
            'cache_hit_rate': (self.cache_hits / (self.cache_hits + self.cache_misses) * 100) if (self.cache_hits + self.cache_misses) > 0 else 0,
            'avg_response_time_ms': sum(self.response_times) / len(self.response_times) if self.response_times else 0,
            'error_count': len(self.errors)
        }
    
    def get_recent_queries(self, limit: int = 100) -> List[Dict[str, Any]]:
        """Get recent queries"""
        return self.query_log[-limit:]
    
    def get_hourly_stats(self, hours: int = 24) -> Dict[str, Any]:
        """Get hourly statistics"""
        cutoff = datetime.now() - timedelta(hours=hours)
        cutoff_key = cutoff.strftime('%Y-%m-%d %H:00')
        
        return {
            k: v for k, v in self.hourly_stats.items()
            if k >= cutoff_key
        }
    
    def export_metrics(self) -> str:
        """Export metrics as JSON"""
        return json.dumps({
            'summary': self.get_summary(),
            'recent_queries': self.get_recent_queries(50),
            'hourly_stats': self.get_hourly_stats(24)
        }, indent=2)

# Global metrics collector
metrics = MetricsCollector()
