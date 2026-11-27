# M106 load test

`loadtest.py` replays the SQL from the M106 course ([m106.ict-bz.ch](https://m106.ict-bz.ch)) against the student servers created by `m106.py`. It has two purposes:

1. **Functional test:** every exercise of the course runs on the new setup. Steps that should fail (e.g. a foreign key violation in the theory) are checked as well.
2. **Load test:** all servers run the course at the same time, with pauses like real students, so you can watch CPU, RAM and disk of the VM.

## Files

| File | Content |
|---|---|
| `course-queries.sql` | All queries, grouped by exercise in course order (see format below) |
| `northwind/Northwind-SQLServer.sql` | Northwind script from the course (project work, day 5) |
| `loadtest.py` | The runner |
| `requirements.txt` | Python dependency (`pymssql`) |
| `results/` | One CSV and one summary per run (ignored by git) |

## Setup (once)

The runner needs `pymssql`. It installs as a self-contained wheel, so no ODBC driver is needed:

```sh
cd dbserver/loadtest
sudo apt install python3-venv     # if not yet installed
python3 -m venv .venv
.venv/bin/pip install -r requirements.txt
```

## Requirements on the servers

- The servers are created and started (`./m106.py create ...` and `./m106.py start`).
- **WideWorldImporters must exist in every server.** The test doesn't create it; this is what the seed is for. Exercise `00 Umgebung prüfen` reports it as a failure if it's missing.
- The runner reads ports and passwords from `../run/state.json`.

## Running

```sh
# Check the query file and show the plan, without running anything
.venv/bin/python loadtest.py --dry-run

# List all exercises and steps
.venv/bin/python loadtest.py --list

# Quick functional test: one server, no pauses
.venv/bin/python loadtest.py --servers 1 --duration 0 --stagger 0

# Load test: all servers in parallel, one loop of about one hour
.venv/bin/python loadtest.py

# Longer load test: 3 loops, at most 8 servers at the same time
.venv/bin/python loadtest.py --loops 3 --parallel 8
```

During the run, watch the VM in a second terminal with `../m106.py status` or `htop`. `Ctrl+C` stops the run after the current steps and still writes the summary.

### Options

| Option | Meaning |
|---|---|
| `--servers 1-8,12` | Only these server numbers (0 = instructor). Default: all in `state.json` |
| `--parallel N` | At most N servers are tested at the same time; the others wait for a free slot. Default: all |
| `--loops N` | How many times each server runs through the whole course. Default 1 |
| `--duration MIN` | Target minutes per loop. The pauses between steps adjust themselves so a loop takes about this long. `0` = no pauses. Default 60 |
| `--stagger SEC` | Random start delay per server, so not all start the same step at the same second. Default 60 |
| `--only TEXT` | Only exercises whose name contains one of the comma-separated texts, e.g. `--only "Tag 3,Tag 4"` |
| `--host IP` | Server address. Default: the IP in `state.json`. Use it to run the test from another machine, e.g. a PC in the course network |
| `--query-timeout SEC` | Maximum time per batch. Default 900 |
| `--state FILE` | Different `state.json` (e.g. copied from another VM) |
| `--results DIR` | Folder for the result files |

### Results

Each run writes two files to `results/`:

- `<time>-results.csv`: one line per step and server with outcome, duration in ms and the error message (`;` separated).
- `<time>-summary.txt`: runs, problems, average and maximum duration per step, plus a list of all problems.

The exit code is 0 when there were no problems, otherwise 1.

| Outcome | Meaning |
|---|---|
| `OK` | Step succeeded as expected |
| `EXPECTED_ERROR` | Step failed, and it should fail (e.g. a constraint violation from the theory) |
| `FAIL` | Step failed unexpectedly. **Problem** |
| `UNEXPECTED_OK` | Step should fail but succeeded. **Problem** |
| `SKIPPED` | No connection to the server. **Problem** |
| `INFO_ERROR` | Step with `@expect any` failed; this is recorded but not counted as a problem |

A failed step doesn't stop the exercise: the following steps run anyway, as they would for a student. A single problem can therefore cause follow-up failures in the same exercise. Look at the first failure of each exercise.

## How it behaves

- Every server gets its own worker. It runs all exercises in course order and opens **one connection per exercise**, like a student with VS Code. `USE`, `EXECUTE AS` and similar settings therefore last until the end of the exercise.
- The session settings are the same as in VS Code (`ANSI_NULLS`, `QUOTED_IDENTIFIER` etc. `ON`).
- All batches of a step run, even after an error, like running a script in VS Code.
- The test logs in as `sa`, just like the students.
- **Repeatable:** the test creates `m106`, `Musterbank` and `Northwind` from scratch each loop. Everything it changes in WideWorldImporters (orders, logins, RLS, masking, keys, columns, index) is removed again by the `Aufräumen` steps.
- Exercise 18 backs up WideWorldImporters and **restores it from that backup** (as in the course). It overwrites its backup files on each loop, so disk usage doesn't grow.

## Query file format

`course-queries.sql` is plain T-SQL with directives in comments, so you can also open it in VS Code and run parts of it by hand.

```sql
-- @exercise 12 Tag 3 · Authentifizierung und Autorisierung
-- @source https://m106.ict-bz.ch/tag-3/datensicherheit/autorisierung-1
-- @database WideWorldImporters      (database the connection starts in, default master)

-- @step Test: ethan darf keine Rechnungen löschen
-- @expect error                     (ok = default, error = must fail, any = only record)
-- @generated                        (no solution in the course, written for the test)
-- @log                              (write the first result row into the report)
EXECUTE AS USER = 'ethan';
DELETE FROM Sales.Invoices WHERE InvoiceID = -1;
REVERT;
GO

-- @step Aufgabe 1: Northwind aus dem Kurs-Script erstellen
-- @include northwind/Northwind-SQLServer.sql
```

When the course changes, edit or add steps here. `--dry-run` checks the file.
