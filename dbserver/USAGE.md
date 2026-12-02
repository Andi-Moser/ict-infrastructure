# DB Server – Usage

`m106.py` creates one **SQL Server 2022 Express** container per student (plus one for the instructor). Each container has its own port, its own `sa` password and its own data volume. When the course ends, everything is removed with one command.

See [readme.md](readme.md) for the background and requirements.

## Overview

| Command | What it does |
|---|---|
| `./m106.py create class.json` | Generates passwords, the compose file and the credentials CSV. Starts nothing |
| `./m106.py start` | Starts all containers and imports the seed into new ones |
| `./m106.py stop` | Stops all containers and keeps their data (e.g. over the weekend) |
| `./m106.py reset <who>` | Wipes the server of one student and starts it fresh (same port and password) |
| `./m106.py status` | Shows the state, CPU and RAM of every container |
| `./m106.py print` | Shows all credentials again and rewrites the CSV |
| `./m106.py destroy` | Removes all containers and data; the VM is ready for the next class |

`./m106.py <command> --help` lists all options of a command.

## 1. Preparing the base VM (once)

The base VM is set up once and cloned for each course.

1. Ubuntu with Docker Engine and the compose plugin ([installation guide](https://docs.docker.com/engine/install/ubuntu/)). Check with `docker compose version`.
2. Add the admin user to the `docker` group so `sudo` isn't needed: `sudo usermod -aG docker $USER`, then log out and back in.
3. Clone this repository.
4. Optional: pull the image now so new clones start faster:
   ```sh
   docker pull mcr.microsoft.com/mssql/server:2022-CU15-ubuntu-22.04
   ```

Python 3 is preinstalled on Ubuntu. The script only uses the standard library, so nothing else is needed.

**Sizing:** SQL Server needs a container memory limit of at least 2 GB. An idle Express instance uses about 0.6–0.9 GB of RAM, and up to roughly 1.5 GB under load (Express caps its buffer pool at about 1.4 GB). As a starting point, plan **1–1.5 GB of RAM per container plus 2–4 GB for the host**. A full class of 18 containers needs about 24–32 GB, or about 14–16 GB per VM when the class is split over two VMs. The load test will give the exact numbers.

## 2. Preparing the class file

Copy `class.example.json` and fill it in:

```json
{
    "module_number": "106",
    "group_number": 1,
    "instructor": { "firstname": "Hans", "lastname": "Muster", "email": "..." },
    "participants": [
        { "firstname": "Anna", "lastname": "Müller", "email": "..." },
        { "firstname": "Luca", "lastname": "Rossi",  "email": "..." }
    ]
}
```

- The **order of the participants matters**: participant 1 is the first entry, participant 2 the second, and so on. The number decides the port.
- `module_number` and `group_number` name the containers (e.g. `m106-g1-03-rossi`).
- `email` isn't used, but it can stay in the file.
- **No comma after the last entry** of a list, otherwise the file isn't valid JSON. The script reports the line and column of the error.

## 3. Creating and starting the servers

Setting up a class takes two steps:

```sh
cd dbserver
./m106.py create class.json --seed seed/example.sql
./m106.py start
```

**`create`** only generates files and doesn't touch Docker:

1. Generates a random `sa` password for every person.
2. Writes `run/state.json`, `run/docker-compose.yml` and `run/credentials.csv`.
3. Prints an overview of the people and ports.

You can print the credentials before the servers run. All settings (ports, limits, seed, IP) are fixed at this point. To change them, run `destroy` and `create` again.

**`start`** starts the servers:

1. Starts all containers. The image is pulled automatically the first time.
2. Waits until every SQL Server answers. The first start takes about 30–90 seconds, longer when many containers start at once.
3. Restores WideWorldImporters (if `--wwi` was given at `create`) and imports the seed script (if `--seed` was given) into every **new** container. A container counts as new when its data volume doesn't exist yet.
4. Reports any container that didn't come up or whose seed failed.

`start` is safe to run again at any time. Running containers keep running, and stopped ones are started again with their data.

### Ports

| Who | Port |
|---|---|
| Instructor | `14330` |
| Participant 1 | `14331` |
| Participant n | `14330 + n` |

Ports depend only on the participant number, not on the VM. That stays true when a class is split. Use `--base-port` to choose a different range.

### Options

| Option | Meaning |
|---|---|
| `--seed FILE` | SQL script that is run as `sa` after each creation or reset (see [Seed script](#seed-script)) |
| `--wwi` | Downloads the WideWorldImporters sample database and restores it after each creation or reset (see [WideWorldImporters](#wideworldimporters)) |
| `--from N --to M` | Only create participants N to M, inclusive (see [Splitting a class](#splitting-a-class-over-several-vms)) |
| `--instructor` / `--no-instructor` | Force or skip the instructor container. By default it's only created when `--from` is 1 |
| `--memory 2g` | Memory limit per container. Minimum `2g` (2000 MB), because SQL Server won't start below that |
| `--cpus 1.5` | CPU limit per container |
| `--ip 10.0.0.5` | IP written to the credentials. By default the script detects the VM's main IP |
| `--base-port 14330` | Port of the instructor; participant n gets base + n |
| `--collation NAME` | Server collation, e.g. `Latin1_General_CI_AS`. By default SQL Server's own default is used (`SQL_Latin1_General_CP1_CI_AS`) |
| `--image IMAGE` | A different SQL Server image (see [Updating the SQL Server version](#updating-the-sql-server-version)) |

`start` has one option: `--timeout 600`, the number of seconds to wait for the containers.

Without `--memory` and `--cpus` the containers have no limits. A memory limit is a ceiling, not a reservation, so 18 × `2g` is fine on a VM with less than 36 GB of RAM, as long as the real usage fits.

### Credentials for the students

`run/credentials.csv` has the columns `firstname;name;ip;port;username;password` and uses `;` as the separator. Excel with Swiss settings opens it directly, umlauts included. Use it for a mail merge or print it.

Run `./m106.py print` to show all credentials in the terminal again.

The password has no characters that are easy to confuse (`0/O`, `1/l/I`). The username is always `sa`.

## 4. Connecting (students)

Students use **VS Code** with the **SQL Server (mssql)** extension:

1. Open the SQL Server view and choose **Add Connection**.
2. **Server name:** `<ip>,<port>`, with a **comma** between IP and port, e.g. `10.200.2.120,14333`.
3. **Authentication type:** SQL Login, **User:** `sa`, **Password:** from the printout.
4. **Trust server certificate:** enabled. The server uses a self-signed certificate, so the connection fails without this.

If a student changes the `sa` password, it stays changed until their server is reset (see below).

## 5. Stopping the servers when not needed

To free the VM's resources over the weekend or between course days:

```sh
./m106.py stop     # Friday evening
./m106.py start    # Monday morning
```

`stop` shuts down all SQL Servers cleanly. Each gets 30 seconds; change this with `--timeout`. All databases, ports and passwords are kept, and `start` brings everything back as it was. The seed is **not** imported again, so student work is kept.

Stopped containers stay stopped after a reboot of the VM. Containers that were running come back on their own.

## 6. Resetting one student's server

When a student has broken their server, or forgot a changed password:

```sh
./m106.py reset 3            # by participant number
./m106.py reset 14333        # by port
./m106.py reset rossi        # by last name (or first name)
./m106.py reset instructor
./m106.py reset 3 7 12       # several at once
```

The script asks for confirmation (use `-y` to skip it). It then:

1. Stops and removes only this student's container.
2. Deletes their data volume, which removes all their databases.
3. Starts a fresh container with the **same port and the original password**.
4. Restores WideWorldImporters and imports the seed script again (if configured).

All other containers keep running. A reset takes about 30–60 seconds. If a name matches several people, the script lists them; use the number instead.

## 7. Monitoring

```sh
./m106.py status
```

The status command shows each container's state (`healthy`, `starting`, `unhealthy`, `stopped`, `missing`). `missing` means the container hasn't been started yet or was removed with its current CPU and memory use, followed by the total and available RAM of the VM. Use it during the load test or when the server feels slow.

For details on a single container:

```sh
docker logs m106-g1-03-rossi
```

## 8. End of the course

```sh
./m106.py destroy
```

You confirm by typing the project name, e.g. `m106-g1` (use `-y` to skip this). This removes all containers, all data volumes, the network and the files in `run/`. **Nothing is kept.** After that you can run `create` for the next class.

Only one class can be set up on a VM at a time. `create` refuses to run while `run/state.json` exists.

## Splitting a class over several VMs

For large classes, each VM creates a part of the class from the **same** class file:

```sh
# VM 1: instructor + participants 1-8
./m106.py create class.json --from 1 --to 8 --seed seed/example.sql
./m106.py start

# VM 2: participants 9-17
./m106.py create class.json --from 9 --seed seed/example.sql
./m106.py start
```

- The instructor container is only created on the VM that runs participant 1. Add `--instructor` to create one on another VM as well.
- Each VM writes its own `run/credentials.csv` with its own IP. Combine the two files for printing.
- Ports stay the same as on a single VM: participant 9 has port `14339` on VM 2.

## Seed script

- The seed is a normal `.sql` file, like the ones students run in VS Code. Use `GO` to separate batches. `seed/example.sql` is a small example.
- It runs as `sa` in the `master` database the first time a container starts, and after every reset, so write it to start from an empty server (`CREATE DATABASE ...`, then `USE ...`).
- The file is mounted read-only into each container. If you change the file during the course, later resets use the new version. Containers that already exist keep their data.
- If the script fails, `start` and `reset` show the last lines of the error and tell you which container is affected. Fix the script and run `reset` for those containers.

## WideWorldImporters

`./m106.py create class.json --wwi` gives every server Microsoft's [WideWorldImporters](https://learn.microsoft.com/sql/samples/wide-world-importers-what-is) sample database:

- `create` downloads `WideWorldImporters-Standard.bak` (121 MB) once into `cache/`. Later runs on the same VM use the cached file, so only the first `create` needs internet access. A partial download is detected and removed.
- The Standard variant is used because it has no In-Memory OLTP or columnstore objects, so it fits the limits of Express.
- The file is mounted **read-only** into every container at `/backup/WideWorldImporters-Standard.bak`.
- `start` (new containers) and `reset` restore it as the database `WideWorldImporters`. A restore takes only a few seconds per container (longer on a busy VM), and containers are restored one after another.
- `--wwi` and `--seed` can be combined. The restore runs first, so the seed script can use or modify `WideWorldImporters`.

Because the backup is mounted, it can also be restored by hand, e.g. to reset only this database or to restore it under a second name for an exercise:

```sql
RESTORE FILELISTONLY FROM DISK = N'/backup/WideWorldImporters-Standard.bak';  -- shows the logical file names

RESTORE DATABASE WideWorldImporters
FROM DISK = N'/backup/WideWorldImporters-Standard.bak'
WITH MOVE N'WWI_Primary'  TO N'/var/opt/mssql/data/WideWorldImporters.mdf',
     MOVE N'WWI_UserData' TO N'/var/opt/mssql/data/WideWorldImporters_UserData.ndf',
     MOVE N'WWI_Log'      TO N'/var/opt/mssql/data/WideWorldImporters.ldf',
     REPLACE;
```

For a copy under another name, change the database name and the three target file names. Check the logical names in the output of `RESTORE FILELISTONLY` if the statement fails.

To get a fresh download, delete `cache/` before running `create`.

## Generated files (`run/`)

| File | Content |
|---|---|
| `state.json` | The source of truth: settings, people, ports and passwords. Commands read it, so don't edit it while containers are running |
| `docker-compose.yml` | Generated from `state.json` (written as JSON, which is valid YAML) |
| `credentials.csv` | Credentials for printing |

The folder is ignored by git, and the files can only be read by the owner, because they contain the passwords.

The containers are regular compose services, so plain Docker commands work as well:

```sh
docker compose -f run/docker-compose.yml ps
docker compose -f run/docker-compose.yml logs p03
```

Containers have `restart: unless-stopped`, so running containers come back on their own after a reboot of the VM. Containers stopped with `./m106.py stop` stay stopped.

## Isolation

- All containers share one Docker network with inter-container communication turned off, so containers can't reach each other.
- From the course network, every port is reachable. Each server is protected only by its `sa` password.
- Firewall rules for the VM are managed manually, outside this script.

## Updating the SQL Server version

The image is pinned in `m106.py` (`DEFAULT_IMAGE`), so a new image release never changes a running course. To update between courses:

1. Choose a tag from the [image list](https://mcr.microsoft.com/en-us/artifact/mar/mssql/server/tags), e.g. a newer `2022-CUxx-ubuntu-22.04`.
2. Test it once with `./m106.py create class.json --image <new image>` and `./m106.py start`, then `destroy`.
3. Change `DEFAULT_IMAGE` and commit.

## Load test

`loadtest/` contains a test that runs every SQL exercise of the course against the servers, in parallel and with pauses like real students. It checks that the course works on this setup and shows how much load the VM can handle. See [loadtest/README.md](loadtest/README.md).

Known differences between the course and this setup are listed in [course-compatibility.md](course-compatibility.md).

## Troubleshooting

| Problem | Solution |
|---|---|
| `Docker or the compose plugin is not usable` | Install the compose plugin, or add the user to the `docker` group and log in again |
| `A class is already set up on this host` | Run `destroy` first, or `print` to see the existing credentials |
| Servers are not reachable on Monday | They were stopped. Run `start` |
| Container `exited` right after start | `docker logs <container>`. Below 2 GB memory or when the VM is out of RAM, SQL Server stops immediately. Then run `reset <number>` |
| `TIMEOUT` during `start` | The VM is overloaded by many containers starting at once. Wait, check `status`, then run `start` again. `reset` the ones that are still not healthy |
| Student can't connect | Check the comma in `ip,port`, *Trust server certificate*, the firewall, and that the container is `healthy` in `status` |
| `Login failed for user 'sa'` | The student probably changed the password. Run `reset` |
| Wrong IP on the printout | Before `start`: delete `run/` and run `create` again with `--ip`. Afterwards: correct the IP in the CSV by hand, or `destroy` and recreate |
