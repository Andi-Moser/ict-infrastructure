#!/usr/bin/env python3
"""
m106.py - one-off MSSQL Express servers for the M106 course.

Creates one SQL Server Express container per student (plus the instructor),
each with its own port, `sa` password and data volume. See USAGE.md.

Only the Python standard library is used, so nothing needs to be installed
apart from Python 3 (preinstalled on Ubuntu) and Docker with the compose plugin.
"""

import argparse
import csv
import json
import os
import re
import secrets
import socket
import subprocess
import sys
import time
import unicodedata
import urllib.request
from pathlib import Path

HERE = Path(__file__).resolve().parent
RUN_DIR = HERE / "run"
STATE_FILE = RUN_DIR / "state.json"
COMPOSE_FILE = RUN_DIR / "docker-compose.yml"
CSV_FILE = RUN_DIR / "credentials.csv"
CACHE_DIR = HERE / "cache"

# WideWorldImporters sample database (Standard variant: no In-Memory OLTP or
# columnstore, so it works within the limits of Express). Downloaded once per
# host by 'create --wwi', mounted read-only and restored into new containers.
WWI_URL = ("https://github.com/Microsoft/sql-server-samples/releases/download/"
           "wide-world-importers-v1.0/WideWorldImporters-Standard.bak")
WWI_SIZE = 126951424  # bytes, to detect broken or partial downloads
WWI_FILE = CACHE_DIR / "WideWorldImporters-Standard.bak"
WWI_MOUNT = "/backup/WideWorldImporters-Standard.bak"
WWI_DB = "WideWorldImporters"

# Pinned on purpose: a new image release must not change a running course.
# Update deliberately between courses (see USAGE.md).
DEFAULT_IMAGE = "mcr.microsoft.com/mssql/server:2022-CU15-ubuntu-22.04"
DEFAULT_BASE_PORT = 14330
DEFAULT_TIMEOUT = 600  # seconds to wait for containers to become healthy
MIN_MEMORY_MB = 2000   # SQL Server on Linux refuses to start below this

# Shell snippet that runs sqlcmd inside the container. Newer images ship
# mssql-tools18 (needs -C to trust the self-signed cert), older ones mssql-tools.
# The password comes from the SQLCMDPASSWORD environment variable.
SQLCMD = (
    'if [ -x /opt/mssql-tools18/bin/sqlcmd ]; then S="/opt/mssql-tools18/bin/sqlcmd -C"; '
    "else S=/opt/mssql-tools/bin/sqlcmd; fi; "
    "$S -S localhost -U sa -b"
)

# Password alphabet without look-alike characters (0/O, 1/l/I) and without
# characters that cause trouble in shells, YAML, CSV or Excel ($ " ' ; , \ `).
UPPER = "ABCDEFGHJKLMNPQRSTUVWXYZ"
LOWER = "abcdefghijkmnpqrstuvwxyz"
DIGITS = "23456789"
SYMBOLS = "!*+-=?"


# --------------------------------------------------------------------------
# Helpers
# --------------------------------------------------------------------------

def die(msg):
    print("ERROR: " + msg, file=sys.stderr)
    sys.exit(1)


def info(msg):
    print(msg, flush=True)


def slug(text):
    text = str(text).strip().lower()
    for src, dst in (("ä", "ae"), ("ö", "oe"), ("ü", "ue"), ("ß", "ss")):
        text = text.replace(src, dst)
    text = unicodedata.normalize("NFKD", text).encode("ascii", "ignore").decode()
    text = re.sub(r"[^a-z0-9]+", "-", text).strip("-")
    return text or "x"


def gen_password(length=14):
    rnd = secrets.SystemRandom()
    # Start with a letter (a leading +, -, = would turn into a formula in Excel)
    chars = [rnd.choice(UPPER), rnd.choice(LOWER), rnd.choice(DIGITS), rnd.choice(SYMBOLS)]
    pool = UPPER + LOWER + DIGITS
    chars += [rnd.choice(pool) for _ in range(length - len(chars) - 1)]
    rnd.shuffle(chars)
    return rnd.choice(UPPER + LOWER) + "".join(chars)


def parse_memory(value):
    m = re.fullmatch(r"\s*(\d+(?:\.\d+)?)\s*([mMgG])[bB]?\s*", value)
    if not m:
        die("Invalid memory value '%s'. Use e.g. 2g, 2.5g or 3072m." % value)
    mb = float(m.group(1)) * (1024 if m.group(2).lower() == "g" else 1)
    if mb < MIN_MEMORY_MB:
        die("Memory limit %s is too low: SQL Server needs at least %d MB to start."
            % (value, MIN_MEMORY_MB))
    return "%dm" % int(mb)


def detect_ip():
    # Opens no connection; only asks the kernel which source IP it would use.
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.connect(("1.1.1.1", 53))
        ip = s.getsockname()[0]
        s.close()
        return ip
    except OSError:
        die("Could not detect the IP of this host. Pass it with --ip.")


def write_private(path, text):
    path.write_text(text, encoding="utf-8")
    os.chmod(str(path), 0o600)


def download_wwi():
    """Download the WWI backup into cache/ unless a complete copy is already there."""
    if WWI_FILE.is_file() and WWI_FILE.stat().st_size == WWI_SIZE:
        info("Using cached %s" % WWI_FILE)
    else:
        CACHE_DIR.mkdir(exist_ok=True)
        part = WWI_FILE.with_name(WWI_FILE.name + ".part")
        info("Downloading WideWorldImporters (%d MB) to %s ..." % (WWI_SIZE // 2**20, WWI_FILE))
        try:
            with urllib.request.urlopen(WWI_URL, timeout=60) as r, open(str(part), "wb") as f:
                while True:
                    chunk = r.read(1 << 20)
                    if not chunk:
                        break
                    f.write(chunk)
        except OSError as e:
            if part.exists():
                part.unlink()
            die("Download of %s failed: %s" % (WWI_URL, e))
        if part.stat().st_size != WWI_SIZE:
            size = part.stat().st_size
            part.unlink()
            die("Download of %s is incomplete (%d of %d bytes). Try again."
                % (WWI_URL, size, WWI_SIZE))
        part.replace(WWI_FILE)
    # SQL Server runs as a non-root user (mssql) inside the container.
    os.chmod(str(WWI_FILE), 0o644)
    return str(WWI_FILE)


def confirm(prompt, expected="yes"):
    try:
        answer = input("%s Type '%s' to continue: " % (prompt, expected))
    except EOFError:
        answer = ""
    if answer.strip() != expected:
        die("Aborted.")


def print_table(headers, rows):
    widths = [len(h) for h in headers]
    for row in rows:
        for i, cell in enumerate(row):
            widths[i] = max(widths[i], len(str(cell)))
    fmt = "  ".join("{:<%d}" % w for w in widths)
    info(fmt.format(*headers))
    info(fmt.format(*("-" * w for w in widths)))
    for row in rows:
        info(fmt.format(*(str(c) for c in row)))


# --------------------------------------------------------------------------
# Docker
# --------------------------------------------------------------------------

def run(cmd, check=True, capture=False):
    try:
        result = subprocess.run(cmd, text=True, capture_output=capture)
    except FileNotFoundError:
        die("'%s' not found. Is Docker installed?" % cmd[0])
    if check and result.returncode != 0:
        msg = "Command failed (exit %d): %s" % (result.returncode, " ".join(cmd))
        if capture:
            msg += "\n" + (result.stderr or result.stdout).strip()
        die(msg)
    return result


def compose(state, *args, **kwargs):
    return run(["docker", "compose", "-p", state["project"], "-f", str(COMPOSE_FILE)] + list(args),
               **kwargs)


def check_docker():
    r = run(["docker", "compose", "version"], check=False, capture=True)
    if r.returncode != 0:
        die("Docker or the compose plugin is not usable:\n%s\n"
            "Hint: is your user in the 'docker' group (or run with sudo)?"
            % (r.stderr or r.stdout).strip())
    # 'compose version' works without the daemon; this one needs access to it.
    r = run(["docker", "info", "--format", "{{.ServerVersion}}"], check=False, capture=True)
    if r.returncode != 0:
        msg = (r.stderr or r.stdout).strip()
        hint = "Is the Docker service running ('sudo systemctl start docker')?"
        if "permission denied" in msg.lower():
            hint = ("Your user may not access Docker. Run 'sudo usermod -aG docker $USER', "
                    "then log out and back in (check with 'groups').")
        die("Cannot connect to the Docker daemon:\n%s\nHint: %s" % (msg, hint))


def container_state(name):
    r = run(["docker", "inspect", "-f",
             "{{.State.Status}} {{if .State.Health}}{{.State.Health.Status}}{{end}}", name],
            check=False, capture=True)
    if r.returncode != 0:
        return "missing", ""
    parts = r.stdout.split()
    return (parts[0] if parts else "unknown"), (parts[1] if len(parts) > 1 else "")


def wait_healthy(people, timeout):
    """Wait until all containers report healthy. Returns the people that failed."""
    pending = {p["container"]: p for p in people}
    failed = []
    start = time.time()
    info("Waiting for %d container(s) to become ready (first start takes ~30-90s)..."
         % len(pending))
    while pending and time.time() - start < timeout:
        for name in list(pending):
            status, health = container_state(name)
            if health == "healthy":
                info("  ready: %s" % name)
                del pending[name]
            elif status in ("exited", "dead", "missing"):
                info("  FAILED: %s (%s)" % (name, status))
                logs = run(["docker", "logs", "--tail", "15", name], check=False, capture=True)
                info("    " + (logs.stdout + logs.stderr).strip().replace("\n", "\n    "))
                failed.append(pending.pop(name))
        if pending:
            time.sleep(5)
    for name, p in pending.items():
        info("  TIMEOUT: %s did not become healthy within %ds" % (name, timeout))
        failed.append(p)
    return failed


def volume_exists(name):
    return run(["docker", "volume", "inspect", name], check=False, capture=True).returncode == 0


def sqlcmd(person, args, label):
    r = run(["docker", "exec", person["container"], "sh", "-c", SQLCMD + " " + args],
            check=False, capture=True)
    if r.returncode == 0:
        info("  %s: %s" % (label, person["container"]))
        return True
    info("  %s FAILED: %s" % (label.upper(), person["container"]))
    out = (r.stdout + r.stderr).strip().splitlines()[-15:]
    info("    " + "\n    ".join(out))
    return False


def restore_wwi(person):
    """Restore WWI, moving each file from its original Windows path to the data dir."""
    # The logical file names are read from the backup instead of hard-coded.
    r = run(["docker", "exec", person["container"], "sh", "-c",
             SQLCMD + " -h -1 -W -s '|' -Q \"SET NOCOUNT ON; RESTORE FILELISTONLY FROM DISK = N'%s'\""
             % WWI_MOUNT], check=False, capture=True)
    moves = []
    for line in r.stdout.splitlines():
        cols = line.split("|")
        if r.returncode == 0 and len(cols) > 2 and cols[2] in ("D", "L", "S"):
            filename = re.split(r"[\\/]", cols[1])[-1]
            moves.append("MOVE N'%s' TO N'/var/opt/mssql/data/%s'" % (cols[0], filename))
    if not moves:
        info("  RESTORE FAILED: %s (cannot read the file list of %s)" % (person["container"], WWI_MOUNT))
        info("    " + (r.stdout + r.stderr).strip().replace("\n", "\n    "))
        return False
    sql = "RESTORE DATABASE %s FROM DISK = N'%s' WITH %s, REPLACE" % (WWI_DB, WWI_MOUNT, ", ".join(moves))
    return sqlcmd(person, '-Q "%s"' % sql, "restored WWI")


def needs_provision(state):
    return bool(state.get("seed") or state.get("wwi"))


def provision(state, person):
    """Fill a fresh container: restore WWI first, then run the seed script (which may use it)."""
    if state.get("wwi") and not restore_wwi(person):
        return False
    if state.get("seed") and not sqlcmd(person, "-i /seed/init.sql", "seeded"):
        return False
    return True


# --------------------------------------------------------------------------
# State / generated files
# --------------------------------------------------------------------------

def load_class(path):
    try:
        text = Path(path).read_text(encoding="utf-8-sig")
    except OSError as e:
        die("Cannot read %s: %s" % (path, e))
    try:
        data = json.loads(text)
    except json.JSONDecodeError as e:
        die("%s is not valid JSON (line %d, column %d): %s\n"
            "Hint: a comma after the last entry of a list is a common cause."
            % (path, e.lineno, e.colno, e.msg))
    for key in ("module_number", "group_number", "instructor", "participants"):
        if key not in data:
            die("%s is missing the key '%s'." % (path, key))
    if not isinstance(data["participants"], list) or not data["participants"]:
        die("%s: 'participants' must be a non-empty list." % path)
    for i, p in enumerate([data["instructor"]] + data["participants"]):
        if not isinstance(p, dict) or not p.get("firstname") or not p.get("lastname"):
            who = "instructor" if i == 0 else "participant %d" % i
            die("%s: %s needs 'firstname' and 'lastname'." % (path, who))
    return data


def load_state():
    if not STATE_FILE.exists():
        die("No class set up on this host (run/state.json missing). Use 'create' first.")
    return json.loads(STATE_FILE.read_text(encoding="utf-8"))


def make_person(state, number, role, src):
    name = "%s-%02d-%s" % (state["project"], number, slug(src["lastname"]))
    return {
        "number": number,
        "role": role,
        "firstname": src["firstname"].strip(),
        "lastname": src["lastname"].strip(),
        "port": state["base_port"] + number,
        "password": gen_password(),
        "service": "p%02d" % number,
        "container": name,
        "volume": "%s-%02d-data" % (state["project"], number),
    }


def build_compose(state):
    healthcheck = SQLCMD.replace("$", "$$") + " -Q 'SELECT 1' -o /dev/null"
    services, volumes = {}, {}
    for p in state["people"]:
        env = {
            "ACCEPT_EULA": "Y",
            "MSSQL_PID": "Express",
            "MSSQL_SA_PASSWORD": p["password"],
            "SQLCMDPASSWORD": p["password"],
            "TZ": "Europe/Zurich",
        }
        if state.get("collation"):
            env["MSSQL_COLLATION"] = state["collation"]
        svc = {
            "image": state["image"],
            "container_name": p["container"],
            "hostname": p["container"],
            "restart": "unless-stopped",
            "environment": env,
            "ports": ["%d:1433" % p["port"]],
            "volumes": ["%s:/var/opt/mssql" % p["volume"]],
            "networks": ["sql"],
            "labels": {"m106.project": state["project"], "m106.number": str(p["number"])},
            "healthcheck": {
                "test": ["CMD-SHELL", healthcheck],
                "interval": "10s",
                "timeout": "10s",
                "retries": 5,
                "start_period": "120s",
            },
        }
        if state.get("seed"):
            svc["volumes"].append("%s:/seed/init.sql:ro" % state["seed"])
        if state.get("wwi"):
            svc["volumes"].append("%s:%s:ro" % (state["wwi"], WWI_MOUNT))
        if state.get("memory"):
            svc["mem_limit"] = state["memory"]
        if state.get("cpus"):
            svc["cpus"] = state["cpus"]
        services[p["service"]] = svc
        volumes[p["volume"]] = {"name": p["volume"]}
    return {
        "name": state["project"],
        "services": services,
        "volumes": volumes,
        "networks": {
            "sql": {
                "name": "%s-net" % state["project"],
                "driver": "bridge",
                # Containers cannot talk to each other, only to the outside.
                "driver_opts": {"com.docker.network.bridge.enable_icc": "false"},
            }
        },
    }


def write_files(state):
    RUN_DIR.mkdir(exist_ok=True)
    write_private(STATE_FILE, json.dumps(state, indent=2, ensure_ascii=False) + "\n")
    # JSON is valid YAML, so no YAML library is needed.
    write_private(COMPOSE_FILE,
                  "# Generated by m106.py - do not edit, change run/state.json or re-create.\n"
                  + json.dumps(build_compose(state), indent=2, ensure_ascii=False) + "\n")
    write_csv(state)


def write_csv(state):
    # utf-8-sig adds a BOM so Excel shows umlauts correctly.
    with open(str(CSV_FILE), "w", newline="", encoding="utf-8-sig") as f:
        w = csv.writer(f, delimiter=";")
        w.writerow(["firstname", "name", "ip", "port", "username", "password"])
        for p in state["people"]:
            w.writerow([p["firstname"], p["lastname"], state["ip"], p["port"], "sa", p["password"]])
    os.chmod(str(CSV_FILE), 0o600)


def find_person(state, term):
    people = state["people"]
    if term.isdigit():
        n = int(term)
        matches = [p for p in people if p["number"] == n or p["port"] == n]
    elif term.lower() == "instructor":
        matches = [p for p in people if p["role"] == "instructor"]
    else:
        t = slug(term)
        matches = [p for p in people
                   if t in (slug(p["lastname"]), slug(p["firstname"]),
                            slug(p["firstname"] + " " + p["lastname"]), p["container"])]
    if not matches:
        die("No container matches '%s'. Use 'status' to list them." % term)
    if len(matches) > 1:
        die("'%s' is ambiguous: %s. Use the number or port instead."
            % (term, ", ".join("%d %s %s" % (p["number"], p["firstname"], p["lastname"])
                               for p in matches)))
    return matches[0]


def people_rows(state, with_password=False):
    rows = []
    for p in state["people"]:
        row = [p["number"], p["role"], "%s %s" % (p["firstname"], p["lastname"]), p["port"]]
        if with_password:
            row.append(p["password"])
        rows.append(row)
    return rows


# --------------------------------------------------------------------------
# Commands
# --------------------------------------------------------------------------

def cmd_create(args):
    if STATE_FILE.exists():
        die("A class is already set up on this host (run/state.json exists).\n"
            "Run 'destroy' first, or use 'print' to show the existing credentials.")
    data = load_class(args.class_file)
    total = len(data["participants"])
    first = args.first if args.first is not None else 1
    last = args.last if args.last is not None else total
    if not 1 <= first <= last <= total:
        die("Invalid range --from %d --to %d (the class has %d participants)." % (first, last, total))
    with_instructor = args.instructor if args.instructor is not None else first == 1

    seed_path = None
    if args.seed:
        sp = Path(args.seed).resolve()
        if not sp.is_file():
            die("Seed file not found: %s" % sp)
        seed_path = str(sp)
    wwi_path = download_wwi() if args.wwi else None

    state = {
        "format": 1,
        "project": "m%s-g%s" % (slug(data["module_number"]), slug(data["group_number"])),
        "image": args.image,
        "ip": args.ip or detect_ip(),
        "base_port": args.base_port,
        "memory": parse_memory(args.memory) if args.memory else None,
        "cpus": args.cpus,
        "collation": args.collation,
        "seed": seed_path,
        "wwi": wwi_path,
        "created": time.strftime("%Y-%m-%d %H:%M:%S"),
        "people": [],
    }
    if with_instructor:
        state["people"].append(make_person(state, 0, "instructor", data["instructor"]))
    for n in range(first, last + 1):
        state["people"].append(make_person(state, n, "student", data["participants"][n - 1]))
    if state["people"][-1]["port"] > 65535:
        die("Ports exceed 65535, choose a lower --base-port.")

    write_files(state)
    info("Project %s: %d container(s), ports %d-%d, host IP %s"
         % (state["project"], len(state["people"]), state["people"][0]["port"],
            state["people"][-1]["port"], state["ip"]))
    info("")
    print_table(["No", "Role", "Name", "Port"], people_rows(state))
    info("")
    info("Files written to %s" % RUN_DIR)
    info("Credentials:     %s" % CSV_FILE)
    info("")
    info("Start the servers with: ./m106.py start")


def cmd_start(args):
    state = load_state()
    check_docker()
    # A container whose volume does not exist yet starts from an empty server
    # and needs the seed. Existing volumes (e.g. after 'stop') keep their data.
    new = [p for p in state["people"] if not volume_exists(p["volume"])]
    info("Starting %d container(s) of project %s (%d new)..."
         % (len(state["people"]), state["project"], len(new)))
    # 'up' pulls the image only if it is missing, so no internet is needed later.
    compose(state, "up", "-d", "--remove-orphans")
    failed = wait_healthy(state["people"], args.timeout)

    seed_failed = []
    to_seed = [p for p in new if p not in failed] if needs_provision(state) else []
    if to_seed:
        info("Restoring/seeding %d new container(s)..." % len(to_seed))
        for p in to_seed:
            if not provision(state, p):
                seed_failed.append(p)

    if failed or seed_failed:
        info("")
        for p in failed:
            info("Not ready:   %s -> check 'docker logs %s', then 'reset %d'"
                 % (p["container"], p["container"], p["number"]))
        for p in seed_failed:
            info("Seed failed: %s -> check the error above, then 'reset %d'"
                 % (p["container"], p["number"]))
        sys.exit(2)
    info("All containers are ready.")


def cmd_stop(args):
    state = load_state()
    check_docker()
    info("Stopping all containers of project %s (data is kept)..." % state["project"])
    # Give SQL Server time to shut down cleanly.
    compose(state, "stop", "--timeout", str(args.timeout))
    info("Stopped. Start them again with: ./m106.py start")


def cmd_reset(args):
    state = load_state()
    targets = []
    for term in args.who:
        p = find_person(state, term)
        if p not in targets:
            targets.append(p)
    names = ", ".join("%d %s %s (port %d)" % (p["number"], p["firstname"], p["lastname"], p["port"])
                      for p in targets)
    if not args.yes:
        confirm("This deletes ALL data of: %s." % names)
    check_docker()
    for p in targets:
        info("Resetting %s ..." % p["container"])
        compose(state, "rm", "--stop", "--force", p["service"], capture=True)
        if volume_exists(p["volume"]):
            run(["docker", "volume", "rm", p["volume"]], capture=True)
        compose(state, "up", "-d", p["service"], capture=True)
    failed = wait_healthy(targets, args.timeout)
    ok = not failed
    if needs_provision(state):
        for p in targets:
            if p not in failed and not provision(state, p):
                ok = False
    if not ok:
        sys.exit(2)
    info("Done. Port and password are unchanged.")


def cmd_status(_args):
    state = load_state()
    check_docker()
    stats = {}
    r = run(["docker", "stats", "--no-stream", "--format", "{{.Name}}\t{{.CPUPerc}}\t{{.MemUsage}}"],
            check=False, capture=True)
    for line in r.stdout.splitlines():
        parts = line.split("\t")
        if len(parts) == 3:
            stats[parts[0]] = (parts[1], parts[2].split("/")[0].strip())
    rows = []
    for p in state["people"]:
        status, health = container_state(p["container"])
        cpu, mem = stats.get(p["container"], ("-", "-"))
        shown = (health or status) if status == "running" else status
        if shown == "exited":
            shown = "stopped"
        rows.append([p["number"], "%s %s" % (p["firstname"], p["lastname"]), p["port"],
                     shown, cpu, mem])
    info("Project %s on %s (image %s)" % (state["project"], state["ip"], state["image"]))
    limits = []
    if state.get("memory"):
        limits.append("memory %s" % state["memory"])
    if state.get("cpus"):
        limits.append("cpus %s" % state["cpus"])
    info("Limits per container: %s" % (", ".join(limits) or "none"))
    info("")
    print_table(["No", "Name", "Port", "State", "CPU", "Memory"], rows)
    try:
        mem = {}
        for line in Path("/proc/meminfo").read_text().splitlines():
            key, value = line.split(":", 1)
            mem[key] = int(value.split()[0]) // 1024
        info("")
        info("Host memory: %d MB total, %d MB available"
             % (mem["MemTotal"], mem["MemAvailable"]))
    except (OSError, KeyError, ValueError):
        pass


def cmd_print(_args):
    state = load_state()
    write_csv(state)
    info("Server IP: %s   Username: sa" % state["ip"])
    info("")
    print_table(["No", "Role", "Name", "Port", "Password"], people_rows(state, with_password=True))
    info("")
    info("CSV written to %s" % CSV_FILE)


def cmd_destroy(args):
    state = load_state()
    if not args.yes:
        confirm("This removes ALL %d containers and their data of project %s."
                % (len(state["people"]), state["project"]), expected=state["project"])
    check_docker()
    if COMPOSE_FILE.exists():
        compose(state, "down", "--volumes", "--remove-orphans")
    for f in (CSV_FILE, COMPOSE_FILE, STATE_FILE):
        if f.exists():
            f.unlink()
    info("Project %s removed. The host is ready for the next class." % state["project"])


# --------------------------------------------------------------------------
# CLI
# --------------------------------------------------------------------------

def main():
    parser = argparse.ArgumentParser(
        description="One-off MSSQL Express servers for the M106 course. See USAGE.md.")
    sub = parser.add_subparsers(dest="command", metavar="COMMAND")
    sub.required = True

    c = sub.add_parser("create", help="generate config and credentials for a class (does not start)")
    c.add_argument("class_file", help="JSON file with instructor and participants")
    c.add_argument("--from", dest="first", type=int,
                   help="first participant number to create (1-based, default 1)")
    c.add_argument("--to", dest="last", type=int,
                   help="last participant number to create (inclusive, default: all)")
    c.add_argument("--instructor", dest="instructor", action="store_true", default=None,
                   help="create the instructor container (default: only when --from is 1)")
    c.add_argument("--no-instructor", dest="instructor", action="store_false",
                   help="do not create the instructor container")
    c.add_argument("--seed", help="SQL script imported into every container after start")
    c.add_argument("--wwi", action="store_true",
                   help="download WideWorldImporters (Standard) and restore it into every container; "
                        "the .bak is also mounted read-only at %s" % WWI_MOUNT)
    c.add_argument("--memory", help="memory limit per container, e.g. 2g (minimum 2000m)")
    c.add_argument("--cpus", type=float, help="CPU limit per container, e.g. 1.5")
    c.add_argument("--ip", help="IP printed on the credentials (default: auto-detect)")
    c.add_argument("--base-port", type=int, default=DEFAULT_BASE_PORT,
                   help="port of the instructor; student n gets base+n (default %d)"
                   % DEFAULT_BASE_PORT)
    c.add_argument("--collation", help="server collation (default: SQL Server default)")
    c.add_argument("--image", default=DEFAULT_IMAGE, help="docker image (default %s)" % DEFAULT_IMAGE)
    c.set_defaults(func=cmd_create)

    st = sub.add_parser("start", help="start all containers (and seed new ones)")
    st.add_argument("--timeout", type=int, default=DEFAULT_TIMEOUT,
                    help="seconds to wait for the containers (default %d)" % DEFAULT_TIMEOUT)
    st.set_defaults(func=cmd_start)

    sp = sub.add_parser("stop", help="stop all containers, keeping their data")
    sp.add_argument("--timeout", type=int, default=30,
                    help="seconds SQL Server gets to shut down cleanly (default 30)")
    sp.set_defaults(func=cmd_stop)

    r = sub.add_parser("reset", help="wipe and recreate the server of one or more people")
    r.add_argument("who", nargs="+",
                   help="number, port, last name, first name or 'instructor'")
    r.add_argument("-y", "--yes", action="store_true", help="do not ask for confirmation")
    r.add_argument("--timeout", type=int, default=DEFAULT_TIMEOUT)
    r.set_defaults(func=cmd_reset)

    s = sub.add_parser("status", help="show state, CPU and memory of all containers")
    s.set_defaults(func=cmd_status)

    p = sub.add_parser("print", help="show credentials and rewrite run/credentials.csv")
    p.set_defaults(func=cmd_print)

    d = sub.add_parser("destroy", help="remove all containers and data of the class")
    d.add_argument("-y", "--yes", action="store_true", help="do not ask for confirmation")
    d.set_defaults(func=cmd_destroy)

    args = parser.parse_args()
    try:
        args.func(args)
    except KeyboardInterrupt:
        die("Interrupted.")


if __name__ == "__main__":
    main()
