#!/usr/bin/env python3
"""
loadtest.py - replay the M106 course queries against the student servers.

Reads the servers from run/state.json (written by m106.py) and the queries
from course-queries.sql. Every selected server gets its own worker that runs
all exercises in course order, one connection per exercise, with pauses
between the steps so that one loop takes about --duration minutes.

Needs pymssql (pip install -r requirements.txt). See README.md.
"""

import argparse
import csv
import json
import random
import re
import sys
import threading
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
DEFAULT_STATE = HERE.parent / "run" / "state.json"
DEFAULT_QUERIES = HERE / "course-queries.sql"
DEFAULT_RESULTS = HERE / "results"

DIRECTIVE = re.compile(r"^\s*--\s*@([a-z]+)\b\s*(.*?)\s*$", re.IGNORECASE)
GO_LINE = re.compile(r"^\s*GO\s*;?\s*$", re.IGNORECASE)

# Session settings like the VS Code mssql extension. FreeTDS (used by pymssql)
# starts with several of them OFF, which breaks e.g. updates on tables with
# filtered indexes or persisted computed columns (both exist in WWI).
SESSION_SETUP = """
SET ANSI_NULLS ON; SET ANSI_PADDING ON; SET ANSI_WARNINGS ON; SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON; SET QUOTED_IDENTIFIER ON; SET NUMERIC_ROUNDABORT OFF;
SET ANSI_NULL_DFLT_ON ON; SET IMPLICIT_TRANSACTIONS OFF; SET TEXTSIZE 2147483647;
"""

OK, EXPECTED_ERROR, FAIL, UNEXPECTED_OK, INFO_ERROR, SKIPPED = (
    "OK", "EXPECTED_ERROR", "FAIL", "UNEXPECTED_OK", "INFO_ERROR", "SKIPPED")
BAD_OUTCOMES = (FAIL, UNEXPECTED_OK, SKIPPED)


def die(msg):
    print("ERROR: " + msg, file=sys.stderr)
    sys.exit(1)


# --------------------------------------------------------------------------
# Parsing the query file
# --------------------------------------------------------------------------

class Step:
    def __init__(self, name, line):
        self.name = name
        self.line = line
        self.expect = "ok"
        self.log = False
        self.generated = False
        self.lines = []
        self.batches = []


class Exercise:
    def __init__(self, name, line):
        self.name = name
        self.line = line
        self.database = "master"
        self.source = ""
        self.steps = []


def read_sql_file(path):
    data = path.read_bytes()
    for enc in ("utf-8-sig", "cp1252"):
        try:
            return data.decode(enc).replace("\r\n", "\n").replace("\r", "\n")
        except UnicodeDecodeError:
            continue
    return data.decode("latin-1")


def split_batches(text):
    batches, current = [], []
    for line in text.split("\n"):
        if GO_LINE.match(line):
            batches.append("\n".join(current))
            current = []
        else:
            current.append(line)
    batches.append("\n".join(current))
    result = []
    for b in batches:
        meaningful = [l for l in b.split("\n") if l.strip() and not l.strip().startswith("--")]
        if meaningful:
            result.append(b.strip("\n"))
    return result


def parse_queries(path):
    exercises = []
    exercise = step = None

    def close_step():
        if step is not None:
            step.batches.extend(split_batches("\n".join(step.lines)))
            if not step.batches:
                die("%s:%d: step '%s' contains no SQL." % (path.name, step.line, step.name))

    for no, line in enumerate(read_sql_file(path).split("\n"), 1):
        m = DIRECTIVE.match(line)
        if not m:
            if step is not None:
                step.lines.append(line)
            continue
        key, value = m.group(1).lower(), m.group(2)
        if key == "exercise":
            close_step()
            step = None
            exercise = Exercise(value, no)
            exercises.append(exercise)
        elif key == "step":
            if exercise is None:
                die("%s:%d: @step before the first @exercise." % (path.name, no))
            close_step()
            step = Step(value, no)
            exercise.steps.append(step)
        elif key in ("database", "source"):
            if exercise is None or step is not None:
                die("%s:%d: @%s belongs right after @exercise." % (path.name, no, key))
            setattr(exercise, key, value)
        elif key == "expect":
            if step is None or value.lower() not in ("ok", "error", "any"):
                die("%s:%d: use '@expect ok|error|any' inside a step." % (path.name, no))
            step.expect = value.lower()
        elif key in ("log", "generated"):
            if step is None:
                die("%s:%d: @%s belongs inside a step." % (path.name, no, key))
            setattr(step, key, True)
        elif key == "include":
            if step is None:
                die("%s:%d: @include belongs inside a step." % (path.name, no))
            inc = (path.parent / value).resolve()
            if not inc.is_file():
                die("%s:%d: include file not found: %s" % (path.name, no, inc))
            step.batches.extend(split_batches("\n".join(step.lines)))
            step.lines = []
            step.batches.extend(split_batches(read_sql_file(inc)))
        else:
            die("%s:%d: unknown directive @%s." % (path.name, no, key))
    close_step()

    for ex in exercises:
        if not ex.steps:
            die("%s:%d: exercise '%s' has no steps." % (path.name, ex.line, ex.name))
    if not exercises:
        die("%s contains no exercises." % path)
    return exercises


# --------------------------------------------------------------------------
# Selection helpers
# --------------------------------------------------------------------------

def parse_number_list(text):
    numbers = set()
    for part in text.split(","):
        part = part.strip()
        if not part:
            continue
        m = re.fullmatch(r"(\d+)\s*-\s*(\d+)", part)
        if m:
            numbers.update(range(int(m.group(1)), int(m.group(2)) + 1))
        elif part.isdigit():
            numbers.add(int(part))
        else:
            die("Invalid number list '%s' (use e.g. 0-8,12)." % text)
    return numbers


def select_exercises(exercises, only):
    if not only:
        return exercises
    terms = [t.strip().lower() for t in only.split(",") if t.strip()]
    selected = [e for e in exercises if any(t in e.name.lower() for t in terms)]
    if not selected:
        die("No exercise matches --only '%s'. Use --list to see them." % only)
    return selected


# --------------------------------------------------------------------------
# Results
# --------------------------------------------------------------------------

class Results:
    def __init__(self, csv_path):
        self.lock = threading.Lock()
        self.csv_file = open(str(csv_path), "w", newline="", encoding="utf-8")
        self.writer = csv.writer(self.csv_file, delimiter=";")
        self.writer.writerow(["time", "number", "port", "loop", "exercise", "step",
                              "expect", "outcome", "ms", "message"])
        self.stats = {}
        self.failures = {}
        self.steps_done = 0
        self.bad = 0

    def record(self, person, loop, exercise, step, outcome, ms, message):
        message = " ".join(str(message or "").split())[:1000]
        with self.lock:
            self.writer.writerow([time.strftime("%Y-%m-%d %H:%M:%S"), person["number"], person["port"],
                                  loop, exercise.name, step.name, step.expect, outcome, ms, message])
            self.csv_file.flush()
            key = (exercise.name, step.name)
            s = self.stats.setdefault(key, {"n": 0, "bad": 0, "ms": 0, "max": 0})
            s["n"] += 1
            s["ms"] += ms
            s["max"] = max(s["max"], ms)
            self.steps_done += 1
            if outcome in BAD_OUTCOMES:
                s["bad"] += 1
                self.bad += 1
                fkey = (exercise.name, step.name, outcome, message[:200])
                self.failures[fkey] = self.failures.get(fkey, 0) + 1
        if outcome in BAD_OUTCOMES:
            print("  [%02d] %s | %s | %s: %s" % (person["number"], exercise.name, step.name,
                                                 outcome, message[:200]), flush=True)

    def close(self):
        self.csv_file.close()


# --------------------------------------------------------------------------
# Running
# --------------------------------------------------------------------------

def connect(pymssql, args, person, database):
    conn = pymssql.connect(server=args.host, port=str(person["port"]), user="sa",
                           password=person["password"], database=database,
                           autocommit=True, login_timeout=args.login_timeout,
                           timeout=args.query_timeout, tds_version="7.3",
                           appname="m106-loadtest")
    cur = conn.cursor()
    cur.execute(SESSION_SETUP)
    return conn


def run_batch(conn, sql, want_row):
    """Run one batch and read all result sets. Returns the first row if wanted."""
    cur = conn.cursor()
    first = None
    try:
        cur.execute(sql)
        while True:
            if cur.description:
                rows = cur.fetchall()
                if want_row and first is None and rows:
                    first = rows[0]
            if not cur.nextset():
                break
    finally:
        try:
            cur.close()
        except Exception:
            pass
    return first


def is_alive(conn):
    try:
        run_batch(conn, "SELECT 1", False)
        return True
    except Exception:
        return False


def run_step(pymssql, conn, step):
    """Run all batches of a step like VS Code does: continue after an error."""
    error = None
    first = None
    start = time.monotonic()
    for sql in step.batches:
        try:
            row = run_batch(conn, sql, step.log)
            if row is not None and first is None:
                first = row
        except pymssql.Error as e:
            if error is None:
                error = format_error(e)
        except Exception as e:  # driver problems, broken connections
            if error is None:
                error = "%s: %s" % (type(e).__name__, e)
    ms = int((time.monotonic() - start) * 1000)

    if step.expect == "ok":
        outcome = FAIL if error else OK
    elif step.expect == "error":
        outcome = EXPECTED_ERROR if error else UNEXPECTED_OK
        if not error:
            error = "the step was expected to fail but succeeded"
    else:
        outcome = INFO_ERROR if error else OK
    message = error or ""
    if first is not None:
        message = (message + " | " if message else "") + "row: " + ", ".join(str(v) for v in first)
    return outcome, ms, message


def format_error(e):
    """Turn pymssql's nested (number, b'message ...') tuples into one line."""
    parts = []

    def walk(x):
        if isinstance(x, (tuple, list)):
            for y in x:
                walk(y)
        elif isinstance(x, (bytes, bytearray)):
            parts.append(x.decode("utf-8", "replace"))
        else:
            parts.append(str(x))

    walk(getattr(e, "args", None) or (str(e),))
    number = parts[0] if parts and parts[0].isdigit() else None
    text = " ".join(p for p in parts if not p.isdigit())
    text = re.sub(r"DB-Lib error message \d+, severity \d+:", " ", text)
    text = text.replace("General SQL Server error: Check messages from the SQL Server", " ")
    text = " ".join(text.split())
    return ("Msg %s: %s" % (number, text)) if number else text


class Pacer:
    """Spreads the remaining time of a loop over the remaining steps."""

    def __init__(self, duration_s, total_steps, stop):
        self.end = time.monotonic() + duration_s
        self.remaining = total_steps
        self.duration_s = duration_s
        self.stop = stop

    def step_done(self, count=1):
        self.remaining = max(0, self.remaining - count)
        if self.duration_s <= 0 or self.remaining == 0:
            return
        left = self.end - time.monotonic()
        if left <= 0:
            return
        delay = left / (self.remaining + 1) * random.uniform(0.5, 1.5)
        self.stop.wait(delay)


def worker(pymssql, args, person, exercises, results, stop, status):
    total_steps = sum(len(e.steps) for e in exercises)
    if args.stagger > 0:
        stop.wait(random.uniform(0, args.stagger))
    for loop in range(1, args.loops + 1):
        if stop.is_set():
            return
        pacer = Pacer(args.duration * 60, total_steps, stop)
        for ex in exercises:
            if stop.is_set():
                return
            status[person["number"]] = "loop %d: %s" % (loop, ex.name)
            try:
                conn = connect(pymssql, args, person, ex.database)
            except Exception as e:
                msg = "connect to %s failed: %s" % (ex.database, format_error(e))
                for step in ex.steps:
                    results.record(person, loop, ex, step, SKIPPED, 0, msg)
                pacer.step_done(len(ex.steps))
                continue
            for step in ex.steps:
                if stop.is_set():
                    break
                outcome, ms, message = run_step(pymssql, conn, step)
                results.record(person, loop, ex, step, outcome, ms, message)
                if outcome in (FAIL, INFO_ERROR, EXPECTED_ERROR) and not is_alive(conn):
                    try:
                        conn.close()
                    except Exception:
                        pass
                    try:
                        conn = connect(pymssql, args, person, ex.database)
                    except Exception:
                        pass
                pacer.step_done()
            try:
                conn.close()
            except Exception:
                pass
        status[person["number"]] = "loop %d done" % loop
    status[person["number"]] = "finished"


def status_printer(results, status, stop, interval, start):
    while not stop.wait(interval):
        elapsed = int(time.monotonic() - start)
        active = sum(1 for s in status.values() if s not in ("finished", "waiting"))
        print("[%02d:%02d:%02d] steps: %d, problems: %d, active workers: %d"
              % (elapsed // 3600, elapsed // 60 % 60, elapsed % 60,
                 results.steps_done, results.bad, active), flush=True)


def write_summary(results, path, args, people, exercises, elapsed):
    lines = []
    lines.append("M106 load test summary")
    lines.append("Servers: %s" % ", ".join("%d (port %d)" % (p["number"], p["port"]) for p in people))
    lines.append("Loops: %d, target duration per loop: %s min, parallel: %d, run time: %d min"
                 % (args.loops, args.duration, args.parallel, elapsed // 60))
    lines.append("Steps run: %d, problems: %d" % (results.steps_done, results.bad))
    lines.append("")
    lines.append("%-70s %6s %6s %9s %9s" % ("Exercise / step", "runs", "bad", "avg ms", "max ms"))
    for ex in exercises:
        lines.append(ex.name)
        for step in ex.steps:
            s = results.stats.get((ex.name, step.name))
            if not s:
                continue
            lines.append("  %-68s %6d %6d %9d %9d"
                         % (step.name[:68], s["n"], s["bad"], s["ms"] // max(1, s["n"]), s["max"]))
    if results.failures:
        lines.append("")
        lines.append("Problems (count, exercise, step, outcome, message):")
        for (ex, step, outcome, msg), count in sorted(results.failures.items(), key=lambda kv: -kv[1]):
            lines.append("  %3dx  %s | %s | %s | %s" % (count, ex, step, outcome, msg))
    text = "\n".join(lines) + "\n"
    path.write_text(text, encoding="utf-8")
    print("")
    print(text)


# --------------------------------------------------------------------------
# CLI
# --------------------------------------------------------------------------

def main():
    p = argparse.ArgumentParser(description="Replay the M106 course queries against the student servers.")
    p.add_argument("--state", default=str(DEFAULT_STATE), help="state.json of m106.py (default: ../run/state.json)")
    p.add_argument("--queries", default=str(DEFAULT_QUERIES), help="query file (default: course-queries.sql)")
    p.add_argument("--host", help="server address (default: the IP from state.json)")
    p.add_argument("--servers", help="server numbers to test, e.g. 1-8,12 (default: all, incl. instructor 0)")
    p.add_argument("--parallel", type=int, help="how many servers are tested at the same time (default: all)")
    p.add_argument("--loops", type=int, default=1, help="how many times each server runs the course (default 1)")
    p.add_argument("--duration", type=float, default=60,
                   help="target minutes per loop; 0 runs without pauses (default 60)")
    p.add_argument("--stagger", type=float, default=60,
                   help="random start delay per worker in seconds, 0 to start all at once (default 60)")
    p.add_argument("--only", help="only exercises whose name contains one of these comma-separated texts")
    p.add_argument("--query-timeout", type=int, default=900, help="seconds per batch (default 900)")
    p.add_argument("--login-timeout", type=int, default=30, help="seconds to connect (default 30)")
    p.add_argument("--status-interval", type=int, default=60, help="seconds between status lines (default 60)")
    p.add_argument("--results", default=str(DEFAULT_RESULTS), help="folder for the result files")
    p.add_argument("--list", action="store_true", help="list exercises and steps, then exit")
    p.add_argument("--dry-run", action="store_true", help="check the query file and the plan, run nothing")
    args = p.parse_args()

    exercises = select_exercises(parse_queries(Path(args.queries)), args.only)
    total_steps = sum(len(e.steps) for e in exercises)
    total_batches = sum(len(s.batches) for e in exercises for s in e.steps)

    if args.list:
        for ex in exercises:
            print("%s  [db: %s]" % (ex.name, ex.database))
            for s in ex.steps:
                flags = []
                if s.expect != "ok":
                    flags.append("expect " + s.expect)
                if s.generated:
                    flags.append("generated")
                print("    - %s (%d batch%s)%s" % (s.name, len(s.batches), "" if len(s.batches) == 1 else "es",
                                                   "  [" + ", ".join(flags) + "]" if flags else ""))
        print("\n%d exercises, %d steps, %d batches" % (len(exercises), total_steps, total_batches))
        return

    state_path = Path(args.state)
    if not state_path.is_file():
        die("State file not found: %s (run 'm106.py create' first or pass --state)." % state_path)
    state = json.loads(state_path.read_text(encoding="utf-8"))
    people = state["people"]
    if args.servers:
        wanted = parse_number_list(args.servers)
        people = [x for x in people if x["number"] in wanted]
        if not people:
            die("No server matches --servers %s." % args.servers)
    args.host = args.host or state["ip"]
    args.parallel = max(1, min(args.parallel or len(people), len(people)))
    if args.loops < 1:
        die("--loops must be at least 1.")

    avg_pause = args.duration * 60 / max(1, total_steps)
    print("%d exercises, %d steps, %d batches per loop" % (len(exercises), total_steps, total_batches))
    print("Servers: %s on %s" % (", ".join(str(x["number"]) for x in people), args.host))
    print("Parallel: %d, loops: %d, target %.0f min per loop (about %.0f s between steps)"
          % (args.parallel, args.loops, args.duration, avg_pause))
    if args.dry_run:
        return

    try:
        import pymssql
    except ImportError:
        die("pymssql is missing. Install it with:\n"
            "  python3 -m venv .venv && .venv/bin/pip install -r requirements.txt\n"
            "and run the script with .venv/bin/python loadtest.py")

    results_dir = Path(args.results)
    results_dir.mkdir(parents=True, exist_ok=True)
    stamp = time.strftime("%Y%m%d-%H%M%S")
    csv_path = results_dir / ("%s-results.csv" % stamp)
    summary_path = results_dir / ("%s-summary.txt" % stamp)
    results = Results(csv_path)
    print("Results: %s" % csv_path)
    print("")

    stop = threading.Event()
    status = {x["number"]: "waiting" for x in people}
    start = time.monotonic()
    printer = threading.Thread(target=status_printer,
                               args=(results, status, stop, args.status_interval, start), daemon=True)
    printer.start()

    queue = list(people)
    queue_lock = threading.Lock()

    def slot():
        while not stop.is_set():
            with queue_lock:
                if not queue:
                    return
                person = queue.pop(0)
            worker(pymssql, args, person, exercises, results, stop, status)

    threads = [threading.Thread(target=slot, daemon=True) for _ in range(args.parallel)]
    for t in threads:
        t.start()
    try:
        while any(t.is_alive() for t in threads):
            time.sleep(1)
    except KeyboardInterrupt:
        print("\nStopping after the current steps (Ctrl+C again to abort)...", flush=True)
        stop.set()
        try:
            for t in threads:
                t.join()
        except KeyboardInterrupt:
            pass
    stop.set()
    results.close()
    write_summary(results, summary_path, args, people, exercises, int(time.monotonic() - start))
    print("Details: %s" % csv_path)
    sys.exit(1 if results.bad else 0)


if __name__ == "__main__":
    main()
