/* Replication health. Run on the Distributor (here: the Publisher). Read-only. */
USE distribution;
SET NOCOUNT ON;

-- 1. Subscriptions: status, latency, pending commands
EXEC sp_replmonitorhelpsubscription @publisher = @@SERVERNAME, @publication_type = 0;

-- 2. Undistributed commands per article
SELECT TOP (20) a.publisher_db, a.article, COUNT(*) AS pending_commands
FROM dbo.MSrepl_commands c
JOIN dbo.MSarticles a ON a.article_id = c.article_id AND a.publisher_database_id = c.publisher_database_id
GROUP BY a.publisher_db, a.article
ORDER BY pending_commands DESC;

-- 3. Last agent errors (last 24 h)
SELECT TOP (50) e.time, e.error_code, e.error_text
FROM dbo.MSrepl_errors e
WHERE e.time > DATEADD(HOUR, -24, GETDATE())
ORDER BY e.time DESC;

-- 4. Latest Distribution Agent messages
SELECT TOP (20) h.time, a.name AS agent, h.comments, h.delivered_commands, h.delivery_latency
FROM dbo.MSdistribution_history h
JOIN dbo.MSdistribution_agents a ON a.id = h.agent_id
ORDER BY h.time DESC;

-- 5. Post a tracer token (then view it in Replication Monitor)
-- EXEC <publication_db>.sys.sp_posttracertoken @publication = N'Pub_AppDb';
