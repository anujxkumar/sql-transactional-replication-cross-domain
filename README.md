# SQL Server transactional replication between independent servers (different domains / on-prem → Azure VM)

> **Use this when:** a database on a SQL Server in one datacenter or domain must be continuously copied to a SQL Server VM in Azure (or another domain) that has no trust with the source, for reporting or as the first step of a migration.
> **Platforms:** SQL Server 2016–2022 (Publisher/Distributor and Subscriber), SQL Server Agent, site-to-site VPN or private connectivity, Azure VM · **Effort:** 1–2 days + initial snapshot time · **Risk:** Medium (agent security, schema changes)

> [!NOTE]
> **In plain words:** This keeps a live copy of a database on another server, in Azure or in another network, updated within seconds or minutes. It's useful for running reports without slowing the main system, or as the first step of a migration, and it works even when the two networks don't trust each other.
>
> **Who it helps:** Database and server admins preparing a migration or a reporting copy.  
> **What you end up with:** A continuously updated copy you can read from or migrate to.  
> **Real-world size:** 1–2 days, plus the time for the first full copy.

**At a glance**

```mermaid
flowchart LR
  P["Publisher<br/>domain A"] --> DIST["Distributor"]
  DIST --> S["Subscriber<br/>domain B"]
  SNAP["Snapshot share"] -.-> S
  A["SQL logins or<br/>matched local accounts"] -.-> DIST
```

## Contents
- [Repository contents](#repository-contents)
- [1. Overview & scope](#1-overview--scope)
- [2. Review / discovery](#2-review--discovery)
- [3. Planning](#3-planning)
- [4. Deployment / configuration](#4-deployment--configuration)
- [5. Validation & testing](#5-validation--testing)
- [6. Rollback](#6-rollback)
- [7. Findings & exceptions](#7-findings--exceptions)
- [8. Lessons learned](#8-lessons-learned)
- [9. Close-out](#9-close-out)
- [References](#references)

## Repository contents
| Path | What it is | Used in |
|---|---|---|
| [`scripts/Test-ReplicationPrereqs.ps1`](scripts/Test-ReplicationPrereqs.ps1) | From each server: real server names (`@@SERVERNAME`), name resolution both ways, TCP 1433, SQL login test, snapshot share write test | [2. Review](#2-review--discovery), [7. Findings](#7-findings--exceptions) |
| [`sql/01-check-server-and-db.sql`](sql/01-check-server-and-db.sql) | `@@SERVERNAME` vs machine name, recovery model, tables without primary keys, LOB columns | [2. Review](#2-review--discovery) |
| [`sql/02-configure-distribution.sql`](sql/02-configure-distribution.sql) | Local Distributor + snapshot folder on a UNC share | [Phase 2](#phase-2--distributor-and-snapshot-share) |
| [`sql/03-create-publication.sql`](sql/03-create-publication.sql) | Transactional publication with all tables that have a primary key | [Phase 3](#phase-3--publication) |
| [`sql/04-push-subscription-sql-auth.sql`](sql/04-push-subscription-sql-auth.sql) | Push subscription that connects to the Subscriber with **SQL authentication** | [Phase 4](#phase-4--push-subscription-sql-authentication) |
| [`sql/05-monitor.sql`](sql/05-monitor.sql) | Latency, undistributed commands, last agent errors | [5. Validation](#5-validation--testing) |
| [`docs/sql-migration-checklist.md`](docs/sql-migration-checklist.md) | Moving databases off old SQL Server 2012 instances (logins, jobs, linked servers, compatibility level) | Follow-on migration |

---

## 1. Overview & scope
~~~text
Publisher + Distributor (source DC, domain A) ──push──► Subscriber (Azure VM, domain B / workgroup)
        snapshot folder: \\SQLSRC01\ReplData        distribution agent connects with a SQL login
~~~
| In scope | Out of scope |
|---|---|
| One-way transactional replication, push subscription, initial snapshot, monitoring | Merge or peer-to-peer replication, Always On, application cut-over |

**End state:** the Subscriber database stays within seconds/minutes of the Publisher and can be used read-only or as a migration target.

---

## 2. Review / discovery
Run on both servers:
```powershell
.\scripts\Test-ReplicationPrereqs.ps1 -Publisher SQLSRC01 -Subscriber AZSQL01 -SnapshotShare \\SQLSRC01\ReplData -SqlLogin repl_sub
```
And in SSMS on the Publisher: [`sql/01-check-server-and-db.sql`](sql/01-check-server-and-db.sql).

| Check | Why it matters |
|---|---|
| `@@SERVERNAME` equals the Windows name on both sides | Replication connects by **server name**; IPs and aliases cause "could not connect to Distributor" |
| Each server resolves the other's name | Add DNS records or hosts entries across the trust boundary |
| TCP 1433 open both ways over the VPN | Agents and SSMS |
| Domains trusted? | If not, Windows authentication between servers fails (SSPI errors) → use SQL logins for cross-server connections |
| Tables without a primary key | Can't be published in transactional replication |
| LOB columns (`varchar(max)`, `nvarchar(max)`, `varbinary(max)`, `xml`) | Default `max text repl size` (65 536 bytes) is too small for many apps |
| Database size and change rate | Snapshot time and network |

---

## 3. Planning
| Decision | Choice |
|---|---|
| Distributor | Local to the Publisher (simplest for one publication) |
| Subscription type | **Push** (agents run on the Distributor; the Subscriber only needs a SQL login) |
| Agent process accounts | Windows accounts on the Publisher's domain (or the SQL Agent service account) with rights to the snapshot share |
| Subscriber connection | **SQL authentication** with a dedicated login that is `db_owner` of the subscription database |
| Snapshot folder | UNC share on the Publisher, not the default `...\MSSQL\ReplData` path under Program Files |
| Initialisation | Snapshot during a quiet window; for very large DBs, initialise from backup instead |

---

## 4. Deployment / configuration

### Phase 1 — Accounts and names
1. On the Subscriber: create the database (empty) and a SQL login `repl_sub` mapped as `db_owner`. Enable mixed mode authentication if it isn't.
2. Make sure each server resolves the other by **name** (DNS or `C:\Windows\System32\drivers\etc\hosts`).
3. If `@@SERVERNAME` doesn't match the machine name, fix it (`sp_dropserver` / `sp_addserver ... 'local'`, restart SQL) before configuring replication.

### Phase 2 — Distributor and snapshot share
1. Create `D:\ReplData`, share it as `ReplData`. Grant the Snapshot, Log Reader and Distribution agent process accounts **Change** on the share and **Modify** on the folder.
2. Run [`sql/02-configure-distribution.sql`](sql/02-configure-distribution.sql) on the Publisher (edit the variables at the top).

### Phase 3 — Publication
Run [`sql/03-create-publication.sql`](sql/03-create-publication.sql) in the published database. It publishes every user table that has a primary key and prints the ones it skipped.

If the app stores large text/binary data, raise the limit on the **Publisher** first:
```sql
EXEC sp_configure 'show advanced options', 1; RECONFIGURE;
EXEC sp_configure 'max text repl size', -1;  RECONFIGURE;   -- -1 = no limit
```

### Phase 4 — Push subscription (SQL authentication)
Run [`sql/04-push-subscription-sql-auth.sql`](sql/04-push-subscription-sql-auth.sql) on the Publisher. Key settings: `@subscriber_security_mode = 0` with the `repl_sub` login, so the Distribution Agent never tries Windows authentication across domains.

### Phase 5 — Snapshot and start
1. Start the Snapshot Agent (Replication Monitor → publication → *Start Snapshot Agent*, or `sp_startpublication_snapshot`).
2. Watch the Distribution Agent apply the snapshot, then switch to continuous delivery.

---

## 5. Validation & testing
```sql
-- on the Publisher, distribution database context is set inside the script
:r .\sql\05-monitor.sql
```
| Test | Expected |
|---|---|
| Replication Monitor | Publication and subscription green; latency in seconds |
| Insert a test row on the Publisher | Appears on the Subscriber within the latency window |
| Tracer token | Round trip recorded (Replication Monitor → Tracer tokens) |
| Row counts per table | Match (allowing for in-flight changes) |
| `05-monitor.sql` error section | No rows from the last hour |

---

## 6. Rollback
Replication doesn't change Publisher data. To remove it: drop the subscription (`sp_dropsubscription`), the publication (`sp_droppublication`), and disable distribution (`sp_dropdistributor`) if nothing else uses it. The Subscriber database remains as a copy.

---

## 7. Findings & exceptions
| # | Error | Cause | Fix |
|---|---|---|---|
| F1 | Snapshot Agent: `Access to the path 'C:\Program Files\Microsoft SQL Server\MSSQL15.MSSQLSERVER\MSSQL\ReplData...' is denied` (worked on one server, not the other) | Agent process account couldn't write to the default folder under Program Files | Moved the snapshot folder to a dedicated UNC share with explicit permissions for the agent accounts |
| F2 | Distribution Agent: `The process could not connect to Distributor '<name>'` | Name used didn't match `@@SERVERNAME` / not resolvable from the other side | Fixed name resolution and used the real server names everywhere |
| F3 | `SSPI handshake failed with error code 0x8009030c, state 14 ... integrated security` | Windows authentication across untrusted domains | Subscriber connection switched to **SQL authentication** (`@subscriber_security_mode = 0`) |
| F4 | `Length of LOB data to be replicated exceeds configured maximum 65536` — still failing right after setting `-1` | The setting is read where the Log Reader runs (the **Publisher**); running agents keep the old value | Set it on the Publisher, restart the Log Reader and Distribution agents; if commands already failed, reinitialise the subscription |
| F5 | `The replication agent has not logged a progress message in 10 minutes` | Usually a large snapshot still being applied, or an agent blocked/waiting | Check `05-monitor.sql`, agent job history and blocking before restarting anything |
| F6 | "This action marks subscription … to be reinitialized from a snapshot" prompt | Reinitialising discards pending commands and re-applies a full snapshot | Do it in a quiet window and only after the cause (e.g. F4) is fixed |

**Exception:** tables without a primary key can't be in a transactional publication; copy them with a scheduled job (or add a key with the app owner's agreement).

---

## 8. Lessons learned
1. Fix names and DNS first; replication is unforgiving about server names.
2. Across domains, use SQL authentication for the Subscriber connection from the start.
3. Never leave the snapshot folder in Program Files; use a share you control.
4. Check LOB sizes before the first snapshot, not after the first failure.

## 9. Close-out
- [ ] Publication, subscription and agent accounts documented
- [ ] Monitoring/alerts on agent failure and latency configured
- [ ] SQL login password stored in the vault; rotation owner named
- [ ] Excluded tables and their alternative copy job documented

## Symptoms and error messages this guide helps with

If you searched for one of these, you're in the right place:

- **"SQL Server replication requires the actual server name to make a connection to the server"**: Connect with the real server name, not an alias or IP.
- **Replication agent: "The process could not connect to Distributor"**: Name resolution, logins or agent accounts across domains.
- **SQL Server transactional replication between untrusted domains**: SQL authentication and hosts-file approach.
- **Snapshot folder access denied for the Distribution Agent**: Share and NTFS permissions.

## References
**Microsoft Learn**
- [Transactional replication](https://learn.microsoft.com/sql/relational-databases/replication/transactional/transactional-replication)
- [Configure distribution](https://learn.microsoft.com/sql/relational-databases/replication/configure-distribution)
- [Secure the snapshot folder](https://learn.microsoft.com/sql/relational-databases/replication/security/secure-the-snapshot-folder) · [Replication agent security model](https://learn.microsoft.com/sql/relational-databases/replication/security/replication-agent-security-model)
- [Create a push subscription](https://learn.microsoft.com/sql/relational-databases/replication/create-a-push-subscription)
- [Server configuration: max text repl size](https://learn.microsoft.com/sql/database-engine/configure-windows/configure-the-max-text-repl-size-server-configuration-option)
- [Reinitialize subscriptions](https://learn.microsoft.com/sql/relational-databases/replication/reinitialize-subscriptions)
- [Monitor replication](https://learn.microsoft.com/sql/relational-databases/replication/monitor/monitoring-replication)
- [Rename a computer that hosts SQL Server](https://learn.microsoft.com/sql/database-engine/install-windows/rename-a-computer-that-hosts-a-stand-alone-instance-of-sql-server)
