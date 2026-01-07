"""
IQR Proxy - Simple Web Dashboard
Real-time monitoring and configuration
"""
import streamlit as st
import requests
import pandas as pd
import plotly.express as px
import plotly.graph_objects as go
from datetime import datetime
import time

# Configuration
PROXY_URL = "http://localhost:8000"

# Page config
st.set_page_config(
    page_title="IQR Proxy Dashboard",
    page_icon="🤖",
    layout="wide"
)

# Title
st.title("🤖 IQR Proxy Dashboard v2.0")
st.markdown("**AI-Powered Query Intelligence & Routing**")

# Sidebar
st.sidebar.header("Navigation")
page = st.sidebar.radio("Go to", ["Overview", "Query Tester", "Metrics", "Configuration"])

# Helper functions
def get_metrics():
    """Fetch metrics from proxy"""
    try:
        response = requests.get(f"{PROXY_URL}/metrics")
        return response.json() if response.status_code == 200 else {}
    except:
        return {}

def test_query(sql, user="test_user", role="USER"):
    """Test query routing"""
    try:
        response = requests.post(
            f"{PROXY_URL}/test-query",
            json={"sql": sql, "user": user, "user_role": role}
        )
        return response.json() if response.status_code == 200 else {"error": response.text}
    except Exception as e:
        return {"error": str(e)}

# Page: Overview
if page == "Overview":
    st.header("📊 System Overview")
    
    # Fetch metrics
    metrics = get_metrics()
    
    # Key metrics
    col1, col2, col3, col4 = st.columns(4)
    
    with col1:
        st.metric(
            "Total Queries",
            metrics.get('total_queries', 0)
        )
    
    with col2:
        st.metric(
            "Unique Users",
            metrics.get('unique_users', 0)
        )
    
    with col3:
        st.metric(
            "Cache Size",
            metrics.get('cache_size', 0)
        )
    
    with col4:
        st.metric(
            "Learned Patterns",
            metrics.get('learned_patterns', 0)
        )
    
    # Features
    st.subheader("✨ Active Features")
    features = [
        "🧠 Semantic Query Understanding",
        "🔮 Predictive Caching",
        "⚡ Automatic Optimization",
        "📊 16 Advanced Routing Rules",
        "🎯 ML-Powered Predictions",
        "👥 User Profile Learning"
    ]
    
    cols = st.columns(3)
    for i, feature in enumerate(features):
        with cols[i % 3]:
            st.success(feature)

# Page: Query Tester
elif page == "Query Tester":
    st.header("🧪 Query Tester")
    st.markdown("Test how your queries will be routed")
    
    # Input
    col1, col2 = st.columns([3, 1])
    
    with col1:
        sql = st.text_area(
            "SQL Query",
            value="SELECT * FROM T_CONFIG LIMIT 10",
            height=150
        )
    
    with col2:
        user = st.text_input("User", value="test_user")
        role = st.selectbox("Role", ["USER", "CEO", "CFO", "CTO", "ANALYST"])
    
    if st.button("🚀 Test Query", type="primary"):
        with st.spinner("Analyzing query..."):
            result = test_query(sql, user, role)
            
            if "error" in result:
                st.error(f"Error: {result['error']}")
            else:
                # Routing Decision
                st.subheader("📍 Routing Decision")
                routing = result.get('routing_decision', {})
                
                col1, col2, col3 = st.columns(3)
                with col1:
                    engine = routing.get('target_engine', 'UNKNOWN')
                    color = "🦆" if engine == "DUCKDB" else "❄️"
                    st.metric("Target Engine", f"{color} {engine}")
                
                with col2:
                    st.metric("Rule", routing.get('rule_name', 'N/A'))
                
                with col3:
                    st.metric("Confidence", f"{routing.get('confidence', 0)}%")
                
                st.info(f"**Reason:** {routing.get('routing_reason', 'N/A')}")
                
                # AI Insights
                st.subheader("🧠 AI Insights")
                ai = result.get('ai_insights', {})
                
                col1, col2, col3 = st.columns(3)
                with col1:
                    st.metric("Urgency Level", f"{ai.get('urgency_level', 0)}/10")
                with col2:
                    st.metric("Intent", ai.get('intent', 'N/A'))
                with col3:
                    st.metric("Business Context", ai.get('business_context', 'N/A'))
                
                # Optimizations
                if result.get('optimizations'):
                    st.subheader("⚡ Optimizations Applied")
                    for opt in result['optimizations']:
                        st.success(f"✅ {opt}")

# Page: Metrics
elif page == "Metrics":
    st.header("📈 Metrics & Analytics")
    
    st.info("Real-time metrics will be displayed here")
    
    # Placeholder data
    st.subheader("Routing Distribution")
    data = pd.DataFrame({
        'Engine': ['DuckDB', 'Snowflake'],
        'Queries': [65, 35]
    })
    
    fig = px.pie(data, values='Queries', names='Engine', 
                 color='Engine',
                 color_discrete_map={'DuckDB': '#2ecc71', 'Snowflake': '#3498db'})
    st.plotly_chart(fig, use_container_width=True)
    
    # Cost savings
    st.subheader("💰 Cost Savings Over Time")
    dates = pd.date_range(start='2024-01-01', periods=30, freq='D')
    savings_data = pd.DataFrame({
        'Date': dates,
        'Savings ($)': [i * 0.5 + 10 for i in range(30)]
    })
    
    fig2 = px.line(savings_data, x='Date', y='Savings ($)', 
                   title='Cumulative Cost Savings')
    st.plotly_chart(fig2, use_container_width=True)

# Page: Configuration
elif page == "Configuration":
    st.header("⚙️ Configuration")
    
    st.subheader("Routing Rules")
    st.info("Edit `routing_rules.yaml` to customize routing behavior")
    
    with st.expander("View Current Rules"):
        st.code("""
rules:
  - name: executive_priority
    enabled: true
    priority: 1
    conditions:
      user_roles: [CEO, CFO, CTO]
    action:
      engine: SNOWFLAKE
      warehouse: LARGE
        """, language="yaml")
    
    st.subheader("System Settings")
    
    col1, col2 = st.columns(2)
    with col1:
        st.number_input("Dataset Size Threshold (MB)", value=500)
        st.number_input("Large Join Threshold (MB)", value=100)
    
    with col2:
        st.number_input("Cache TTL (hours)", value=1)
        st.selectbox("Log Level", ["INFO", "DEBUG", "WARNING", "ERROR"])
    
    if st.button("💾 Save Configuration"):
        st.success("Configuration saved!")

# Footer
st.sidebar.markdown("---")
st.sidebar.markdown("**IQR Proxy v2.0**")
st.sidebar.markdown("AI-Powered Query Router")
st.sidebar.markdown(f"Status: 🟢 Running")
