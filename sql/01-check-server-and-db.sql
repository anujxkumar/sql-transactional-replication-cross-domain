/* Run on the Publisher (and the server name part on the Subscriber). Read-only. */
SET NOCOUNT ON;

-- 1. Server name must match the machine name for replication
SELECT @@SERVERNAME                                   AS [@@SERVERNAME],
       CAST(SERVERPROPERTY('MachineName') AS sysname)  AS MachineName,
       CAST(SERVERPROPERTY('ServerName')  AS sysname)  AS ServerProperty_ServerName,
       CAST(SERVERPROPERTY('ProductVersion') AS sysname) AS Version,
       CAST(SERVERPROPERTY('IsIntegratedSecurityOnly') AS int) AS WindowsAuthOnly;   -- 1 = mixed mode is OFF

-- 2. Database to publish (change the name)
DECLARE @db sysname = N'AppDb';
SELECT name, recovery_model_desc, compatibility_level, is_published
FROM sys.databases WHERE name = @db;

-- 3. Tables without a primary key (cannot be in a transactional publication)
EXEC (N'USE ' + QUOTENAME(@db) + N';
SELECT s.name AS SchemaName, t.name AS TableName
FROM sys.tables t JOIN sys.schemas s ON s.schema_id = t.schema_id
WHERE t.is_ms_shipped = 0
  AND NOT EXISTS (SELECT 1 FROM sys.key_constraints k WHERE k.parent_object_id = t.object_id AND k.type = ''PK'')
ORDER BY 1,2;');

-- 4. LOB columns (check against "max text repl size")
EXEC (N'USE ' + QUOTENAME(@db) + N';
SELECT OBJECT_SCHEMA_NAME(c.object_id) AS SchemaName, OBJECT_NAME(c.object_id) AS TableName, c.name AS ColumnName,
       TYPE_NAME(c.user_type_id) AS DataType
FROM sys.columns c JOIN sys.tables t ON t.object_id = c.object_id
WHERE t.is_ms_shipped = 0
  AND (c.max_length = -1 OR TYPE_NAME(c.user_type_id) IN (''text'',''ntext'',''image'',''xml''))
ORDER BY 1,2,3;');

-- 5. Current max text repl size
SELECT name, value_in_use FROM sys.configurations WHERE name = 'max text repl size (B)';
