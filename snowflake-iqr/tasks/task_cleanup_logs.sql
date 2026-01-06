-- ============================================================================
-- Snowflake Native App: Intelligent Query Router (IQR)
-- Scheduled Task: Cleanup Logs
-- ============================================================================
-- Runs daily to purge execution logs older than 30 days
-- Maintains T_EXECUTION_LOG retention policy
-- ============================================================================

USE SCHEMA IQR_APP.APP;

CREATE OR REPLACE TASK TASK_CLEANUP_LOGS
  WAREHOUSE = IQR_WH
  SCHEDULE = '1440 MINUTE'  -- Run daily (24 hours)
  COMMENT = 'Purges execution logs older than 30 days'
AS
BEGIN
  -- Delete logs older than 30 days
  DELETE FROM T_EXECUTION_LOG
  WHERE created_at < DATEADD('DAY', -30, CURRENT_DATE());
  
  -- Also clean up stale metadata cache entries
  DELETE FROM T_METADATA_CACHE
  WHERE valid_until < CURRENT_TIMESTAMP()
    AND created_at < DATEADD('DAY', -7, CURRENT_DATE());  -- Keep for 7 days even if expired
  
  -- Clean up old routing decisions (aligned with execution log retention)
  DELETE FROM T_ROUTING_DECISIONS
  WHERE decided_at < DATEADD('DAY', -30, CURRENT_DATE());
  
  -- Log cleanup activity to audit log
  INSERT INTO T_AUDIT_LOG (
    audit_id,
    event_type,
    event_action,
    user_role,
    user_name,
    resource_type,
    status,
    event_timestamp
  ) VALUES (
    UUID_STRING(),
    'ADMIN_ACTION',
    'LOG_CLEANUP',
    'SYSTEM',
    'TASK_CLEANUP_LOGS',
    'TABLE',
    'SUCCESS',
    CURRENT_TIMESTAMP()
  );
END;


-- Add comment before resuming
COMMENT ON TASK TASK_CLEANUP_LOGS IS 
  'Daily cleanup of execution logs older than 30 days and expired cache entries';

-- Start the task
ALTER TASK TASK_CLEANUP_LOGS RESUME;

