-- Run after 01_segmentation.sql, in the same SQLite connection.
SELECT COUNT(*) AS cohort_sessions, COUNT(DISTINCT user_id) AS cohort_users,
       SUM(cancellation) AS cancellation_events FROM eligible;
SELECT COUNT(*) AS rows, COUNT(DISTINCT user_id) AS unique_users,
       SUM(cancel_rate > 0) AS users_with_cancellation
FROM user_features;
SELECT COUNT(*) AS assignments, COUNT(DISTINCT user_id) AS assigned_users FROM assignments;
SELECT perk_assigned, COUNT(*) AS users FROM assignments GROUP BY perk_assigned ORDER BY users DESC;
