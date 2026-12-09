/* Create a transactional publication with every user table that has a primary key.
   Run on the Publisher, in the database to publish. Edit the variables first. */
DECLARE @db           sysname = DB_NAME();
DECLARE @publication  sysname = N'Pub_' + DB_NAME();
DECLARE @agentLogin   nvarchar(257) = N'DOMAINA\svc-repl';   -- Windows account for Snapshot/Log Reader agents
DECLARE @agentPwd     sysname = N'<password>';

-- 1. Enable the database for publishing
EXEC sp_replicationdboption @dbname = @db, @optname = N'publish', @value = N'true';

-- 2. Log Reader agent
EXEC sp_addlogreader_agent @job_login = @agentLogin, @job_password = @agentPwd, @publisher_security_mode = 1;

-- 3. Publication (continuous)
EXEC sp_addpublication
     @publication = @publication,
     @status = N'active',
     @allow_push = N'true',
     @allow_pull = N'false',
     @independent_agent = N'true',
     @immediate_sync = N'false',
     @repl_freq = N'continuous',
     @description = N'Transactional publication to Azure subscriber';

-- 4. Snapshot agent
EXEC sp_addpublication_snapshot @publication = @publication,
     @job_login = @agentLogin, @job_password = @agentPwd, @publisher_security_mode = 1;

-- 5. Articles: all user tables with a primary key
DECLARE @schema sysname, @table sysname, @article sysname;
DECLARE c CURSOR LOCAL FAST_FORWARD FOR
    SELECT s.name, t.name
    FROM sys.tables t JOIN sys.schemas s ON s.schema_id = t.schema_id
    WHERE t.is_ms_shipped = 0
      AND EXISTS (SELECT 1 FROM sys.key_constraints k WHERE k.parent_object_id = t.object_id AND k.type = 'PK');
OPEN c; FETCH NEXT FROM c INTO @schema, @table;
WHILE @@FETCH_STATUS = 0
BEGIN
    SET @article = @schema + N'_' + @table;
    EXEC sp_addarticle @publication = @publication, @article = @article,
         @source_owner = @schema, @source_object = @table,
         @destination_owner = @schema, @destination_table = @table,
         @type = N'logbased', @pre_creation_cmd = N'drop', @schema_option = 0x000000000803509F;
    FETCH NEXT FROM c INTO @schema, @table;
END
CLOSE c; DEALLOCATE c;

-- Tables skipped (no primary key)
SELECT s.name AS SchemaName, t.name AS SkippedTable
FROM sys.tables t JOIN sys.schemas s ON s.schema_id = t.schema_id
WHERE t.is_ms_shipped = 0
  AND NOT EXISTS (SELECT 1 FROM sys.key_constraints k WHERE k.parent_object_id = t.object_id AND k.type = 'PK');
