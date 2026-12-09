/* Push subscription to a Subscriber in another domain, using SQL authentication.
   Run on the Publisher, in the published database. Edit the variables first. */
DECLARE @publication   sysname = N'Pub_' + DB_NAME();
DECLARE @subscriber    sysname = N'AZSQL01';           -- must resolve by this name; matches its @@SERVERNAME
DECLARE @subscriberDb  sysname = N'AppDb';
DECLARE @subLogin      sysname = N'repl_sub';          -- SQL login, db_owner on @subscriberDb
DECLARE @subPassword   sysname = N'<password>';
DECLARE @agentLogin    nvarchar(257) = N'DOMAINA\svc-repl';  -- Distribution agent process account (on the Distributor)
DECLARE @agentPwd      sysname = N'<password>';

EXEC sp_addsubscription
     @publication = @publication,
     @subscriber = @subscriber,
     @destination_db = @subscriberDb,
     @subscription_type = N'Push',
     @sync_type = N'automatic',          -- initialise from snapshot
     @article = N'all',
     @update_mode = N'read only';

EXEC sp_addpushsubscription_agent
     @publication = @publication,
     @subscriber = @subscriber,
     @subscriber_db = @subscriberDb,
     @job_login = @agentLogin,
     @job_password = @agentPwd,
     @subscriber_security_mode = 0,      -- 0 = SQL authentication to the Subscriber (avoids SSPI across domains)
     @subscriber_login = @subLogin,
     @subscriber_password = @subPassword,
     @frequency_type = 64;               -- run continuously

-- Generate the first snapshot
EXEC sp_startpublication_snapshot @publication = @publication;
