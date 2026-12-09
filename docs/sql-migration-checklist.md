# Checklist: moving databases off old SQL Server instances

Typical scope: several databases on older instances (e.g. SQL Server 2012) consolidated onto two new, supported instances.

## Discovery (per instance)
- [ ] Databases: size, recovery model, compatibility level, owner, collation
- [ ] Logins (SQL and Windows) and which databases they map to; orphaned users
- [ ] SQL Agent jobs, operators, alerts, Database Mail profiles
- [ ] Linked servers, credentials, proxies
- [ ] SSIS packages / SSRS reports / maintenance plans
- [ ] Connection strings: which apps point at which instance, by name, alias or IP
- [ ] Encryption: TDE certificates, backup encryption, Always Encrypted keys
- [ ] Features used per DB (`sys.dm_db_persisted_sku_features`)

## Plan
- [ ] Target instance per database; same collation unless the app owner agrees otherwise
- [ ] Method: backup/restore (most cases), or transactional replication / log shipping to shrink the cut-over window
- [ ] Compatibility level: keep the old level at first, raise after testing (Query Store on before raising)
- [ ] DNS alias (CNAME) for the old server name so apps don't need new connection strings

## Cut-over
1. Stop application services; final log backup `WITH NORECOVERY` on the source.
2. Restore the final log on the target `WITH RECOVERY`.
3. Transfer logins with SIDs (e.g. dbatools `Copy-DbaLogin`, or `sp_help_revlogin`), fix orphaned users.
4. Copy jobs, linked servers, Database Mail (dbatools `Copy-DbaAgentJob`, `Copy-DbaLinkedServer`, `Copy-DbaDbMail`).
5. Repoint the DNS alias / connection strings; start the apps; smoke test.
6. Source databases set to READ_ONLY or offline; keep for the agreed period.

## After
- [ ] Backups and integrity checks scheduled on the new instance
- [ ] Monitoring updated; old instance decommissioned after sign-off

References
- [Upgrade SQL Server](https://learn.microsoft.com/sql/database-engine/install-windows/upgrade-sql-server)
- [Database compatibility level](https://learn.microsoft.com/sql/t-sql/statements/alter-database-transact-sql-compatibility-level)
- [Transfer logins and passwords between instances](https://learn.microsoft.com/troubleshoot/sql/database-engine/security/transfer-logins-passwords-between-instances)
