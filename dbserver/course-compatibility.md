# M106 course vs. the new DB server setup

What will **not** work, or works differently, when students use the Docker servers from `m106.py` instead of a local SQL Server Express on Windows. This is based on a full read of the course at [m106.ict-bz.ch](https://m106.ict-bz.ch) on 2026-11-05, including the Northwind script and `Aufgaben_Programmierung.sql`.

These findings come from reading the material and writing the test (`loadtest/`). They have **not yet been confirmed on a running server**. Run the load test on the VM to confirm or rule out the items marked *(verify)*.

Not covered: the written exam and the Umsetzungsarbeit (both on Moodle), and the solutions on Moodle.

---

## 1. Blocking: WideWorldImporters as `.sql` (decision needed)

The course has students download `WideWorldImporters-Full.bak` and restore it. On the server, students can't place files, and the plan is to switch to `.sql` files.

**There is no official `.sql` version of WideWorldImporters.** Microsoft only publishes `.bak` and `.bacpac` files ([release v1.0](https://github.com/microsoft/sql-server-samples/releases/tag/wide-world-importers-v1.0)). The SSDT source project rebuilds the schema, but it generates the data randomly with a simulation procedure, so the data would differ from the course solutions ([data generation](https://github.com/MicrosoftDocs/sql-docs/blob/live/docs/samples/wide-world-importers-generate-data.md)).

Options:

| Option | How | Pros | Cons |
|---|---|---|---|
| **A. Seed restores the `.bak` (recommended)** | Mount `WideWorldImporters-Full.bak` into the containers. The seed script runs `RESTORE DATABASE ... WITH MOVE` to Linux paths | Same data as the course. Fast (seconds to a minute). Students start with WWI in place, and `reset` restores it | The restore exercise on day 1 changes: students don't restore WWI themselves. `m106.py` needs a small change to mount the `.bak` next to the seed |
| B. Generate a `.sql` from a restored WWI | Restore once, then script schema and data (SSMS "Generate Scripts" with data, or `mssql-scripter`) | Students could run it themselves | Several hundred thousand `INSERT`s (Sales.OrderLines, InvoiceLines, StockItemTransactions, …) give a script of hundreds of MB. Too large for VS Code, and slow even with `sqlcmd`. Temporal tables, memory-optimized tables and sequences need special handling |
| C. Seed imports the `.bacpac` | `sqlpackage /Action:Import` in the seed | Official file | Needs `sqlpackage` in or next to the container. Slower than A |

The load test assumes WWI already exists, so it works with any of the three options.

## 2. Things that don't work on the new setup

| Course location | What happens | Fix |
|---|---|---|
| Tag 1 › WWI › *Datenbank wiederherstellen*, Tag 4 › *Datenbanksicherung*, FAQ (restore) | Students can't put a `.bak` file on the server. There is no file upload | See section 1. Students can still back up and restore databases that are already on the server (e.g. Northwind) |
| Tag 4 › *Datenbanksicherung*, FAQ | All paths are Windows paths (`C:\Program Files\Microsoft SQL Server\MSSQL16...`). SQL Server on Linux maps `C:\` to `/`, so these folders don't exist and `BACKUP`/`RESTORE` fail | Use `/var/opt/mssql/data/<name>.bak`, or just `N'<name>.bak'` (default backup folder). The `MOVE ... TO 'C:\...'` examples in the FAQ need Linux paths as well |
| Projektarbeit › Aufgabe 2 ("Backupfolder deiner SQL-Instanz") | Works, but the folder is `/var/opt/mssql/data` | Mention the path in the exercise |
| Backups in general | Students can't download or view their `.bak` files. Backups stay in the container | Explain that backups stay on the server |
| Tag 4 › *Datenbanksicherung* (`WITH NOFORMAT, NOINIT`) | `NOINIT` **adds** a new backup to the same file every time. Each repeated WWI backup makes the file bigger and fills the VM's disk | Use `WITH INIT` (or `FORMAT, INIT`) in the course examples |
| Tag 3 › *Verschlüsselung* › TDE | Not supported in Express (the course already says so). Same on the server | Nothing to do |
| Tag 3 › *Authentifizierung* (Windows authentication) | Not available: the container runs on Linux without a domain. Only SQL logins work | Mention it in the theory |
| Infrastruktur und Tools, FAQ (Mac/Docker) | Installation steps, `localhost\SQLEXPRESS` and the Mac/Docker hints no longer apply | Replace with the connection instructions: `<ip>,<port>`, user `sa`, *Trust server certificate* (see `USAGE.md`) |

## 3. Differences to check *(verify)*

| Topic | Course environment | New setup | Impact |
|---|---|---|---|
| **SQL Server version** | The course installs **SQL Server 2025 Express** | Image `2022-CU15` (Express) | Features that only exist in 2025 aren't available. **A `.bak` made on 2025 can't be restored on 2022** (relevant if a WWI or exam backup is ever created on 2025). Consider switching `DEFAULT_IMAGE` to a pinned 2025 tag after testing it |
| **Language / date format** | German Windows (the course even requires *Deutsch/Deutschland*). The default language is then likely German (`dmy`) | Linux container: `us_english` (`mdy`) | Date literals like `'31.12.9999'` (Aufgaben DDL) or `'24.12.2004'` fail. `DATENAME(month, …)` returns English names. Exercise `00` of the load test shows this (`INFO_ERROR` = English). Fix: `ALTER LOGIN sa WITH DEFAULT_LANGUAGE = Deutsch;` in the seed script, or teach ISO dates (`'99991231'`) |
| Collation | Windows with a German locale: usually `Latin1_General_CI_AS` | `SQL_Latin1_General_CP1_CI_AS` | Both are case-insensitive. Small differences in sort order. Can be set with `create --collation Latin1_General_CI_AS` |
| Time zone | Local Windows time | `TZ=Europe/Zurich` is set | `GETDATE()` should show local time. Load test step "Datum und Uhrzeit des Servers" logs it |
| WWI on Linux | Windows | WWI-Full uses In-Memory OLTP (memory-optimized tables), temporal tables and partitioning. All are supported by Express on Linux | Restore, backup and the exercises should work. The load test restores WWI from its own backup |
| Resources | One server per laptop | Up to 18 servers on one VM | The load test is meant to measure this. The heaviest steps are the Northwind script (run twice per loop), encrypting 97k rows of `Sales.CustomerTransactions`, the WWI backup and restore, and `CustomerBadge` |

## 4. Not a problem, but worth knowing

- **Students have `sa`.** They can drop logins, change the `sa` password, or `SHUTDOWN` their server. `./m106.py reset <n>` fixes all of these. After a `SHUTDOWN`, Docker restarts the container automatically.
- **Logins are per server.** Exercises that create logins (`ethan`, `stella`, `test`) don't conflict between students, because each student has their own server.
- **Execution plans** (*Estimated Plan* in VS Code, `SET SHOWPLAN_XML`) work over the network.
- **Row Level Security, Dynamic Data Masking and column encryption** are all available in Express. They're covered by the load test.

## 5. Course material issues found while writing the test

These problems exist in the course itself, independent of the new server.

| Page | Issue |
|---|---|
| Tag 1 › Schlüsselfelder | The composite key example runs `CREATE TABLE verkauf.kunden` again, which fails because the table exists. The same happens with `ALTER TABLE … ADD PRIMARY KEY` when a PK already exists. The page says to run all blocks |
| Tag 1 › Schlüsselfelder / Cascading | If students run all blocks as instructed, the unnamed duplicate FK stays in place. Cascading then still can't delete customer 2, and *Sinn von benannten Constraints* has already dropped `fk_bestellungen_kunden`, so the next `DROP CONSTRAINT` fails |
| Tag 1 › Aufgaben DDL | The default value `'31.12.9999'` depends on the language (see section 3) |
| Tag 2 › Aufgaben Transaktionen | `OUTPUT INSERTED.OrderID INTO @NewOrderID` with a scalar variable is invalid T-SQL. It needs a table variable (`DECLARE @t TABLE (OrderID INT)`) |
| Tag 2 › Geld überweisen (Zusatz) | `'… an Konto ' + @AccountIDRecipient` fails with a conversion error because the variable is an `INT`. Use `CONCAT` or `CAST` |
| Tag 2 › Unterabfragen | Mentions Azure Data Studio, which has been retired. Aufgabe 3's solution comment says 6000 while the task says 50'000 |
| Tag 5 › Aufgaben Programmierung | "Funktion, die zufällig einen Angestellten ausgibt": `NEWID()` and `RAND()` aren't allowed inside functions. It needs a workaround (e.g. a view that returns `RAND()`) |
| Projektarbeit › Aufgaben 9 and 17 | Renaming `payroll_accounting` and moving `Employees` to the `hr` schema breaks the view from Aufgabe 6. This may be intended as a learning effect |
