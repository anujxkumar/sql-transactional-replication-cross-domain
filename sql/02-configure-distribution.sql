/* Configure a local Distributor on the Publisher, with the snapshot folder on a UNC share.
   Run on the Publisher as sysadmin. Edit the variables first. */
USE master;
DECLARE @distributor  sysname       = @@SERVERNAME;          -- local distributor
DECLARE @distDb       sysname       = N'distribution';
DECLARE @snapshotUnc  nvarchar(255) = N'\\SQLSRC01\ReplData'; -- share created in Phase 2
DECLARE @distPassword sysname       = N'<strong-password>';   -- password for the distributor_admin link

-- 1. Distributor
EXEC sp_adddistributor @distributor = @distributor, @password = @distPassword;

-- 2. Distribution database (default file locations)
EXEC sp_adddistributiondb
     @database = @distDb,
     @security_mode = 1,              -- Windows auth for the local connection
     @min_distretention = 0,
     @max_distretention = 72,         -- hours
     @history_retention = 48;

-- 3. Register this server as a Publisher using the UNC snapshot folder
EXEC sp_adddistpublisher
     @publisher = @@SERVERNAME,
     @distribution_db = @distDb,
     @security_mode = 1,
     @working_directory = @snapshotUnc,
     @publisher_type = N'MSSQLSERVER';

SELECT name, data_source FROM sys.servers WHERE is_distributor = 1;
