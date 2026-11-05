# Open Questions – DB Server

Please answer below each question (replace `_Answer:_` with your answer).

## Accounts & access

### 1. Input JSON format
What fields does the class JSON have (first name, last name, email, class ID, ...)? An example file would be ideal. How should duplicate names and umlauts be handled (e.g. `Müller` → `mueller`)?

_Answer:_

{
    "module_number": "106",
    "group_number": 1,
    "instructor": {
        "firstname": "Test",
        "lastname": "Name",
        "email": "<<EMAIL>>"
    },
    "participants": [
        {
        "firstname": "Test2",
        "lastname": "Name",
        "email": "<<EMAIL>>"
        },
        {
        "firstname": "Test3",
        "lastname": "Name",
        "email": "<<EMAIL>>"
        },
    ]
}

The names are only used for the generated csv - the students will only need a port, password and the user account (see below)

### 2. Student rights inside the container
Should students get `sa`, or a dedicated login with `sysadmin` while `sa` stays with the instructor? (Students need to create and drop databases either way.)

_Answer:_

They get the sa account

### 3. Instructor access
Should the instructor only get their own container, or also be able to log into every student container (for helping and checking work)?

_Answer:_

The instructor needs their own container to show examples. Since they also get all passwords, they can login to each database

### 4. Isolation
All containers publish ports on the same VM IP, so student A can reach student B's port. Only the password protects B's server. Is that enough, or are firewall rules per student IP also needed? (Containers can't talk to each other, because each gets its own Docker network.)

_Answer:_

Ah yes, forget about this requirement. If the users share their passwords it's likely their own fault

## What happens in the course

### 5. How do students import databases?
- Running `.sql` scripts from their client?
- Restoring `.bak` files?
- `BULK INSERT` from CSV files?

For `.bak` and `BULK INSERT` the file must be on the server's filesystem, which would require a read-only folder of course files mounted into every container.

_Answer:_

They are running the sql files from their own container

### 6. Client, version, collation
Which client do students use (SSMS, VS Code, DBeaver, ...)? Note: current clients encrypt connections by default, so students will need to tick "Trust server certificate".
Which SQL Server version (2022 / 2025) and collation (e.g. `Latin1_General_CI_AS`) does the course material expect?

_Answer:_

They use VS Code with some extension (MSSQL extension for Visual Studio Code)

## Resetting & teardown

### 7. Who resets a broken server?
The instructor with a command, or the student themselves (e.g. through a small web page)? Should the port and password stay the same after a reset? (Assumed: yes.)

_Answer:_

The only way to reset the broken server is through me. I will just need a script which I will run on the server. This basically amounts to stopping and destroying the container and then starting it again (after also deleting the volume)

### 8. End of course
Does anything need exporting before teardown (for grading or exams), or is it a plain wipe?

_Answer:_

It's a plain wipe, nothing is needed

## Sizing & environment

### 9. Class size and VM resources
How many students per class (max)? How much RAM/CPU is realistic for the VM?
Note: SQL Server on Linux won't start with a memory limit below ~2 GB. An idle Express instance uses roughly 0.6–0.9 GB, so plan about 1–1.5 GB of real RAM per student, plus a few GB for the host.

_Answer:_

The maximum of students is 16, sometimes 17. Including the instructor this make for a maximum number of 18 containers. This is the reason we may want to split it up over several machines

### 10. Internet access on the VM
Can the VM pull images from `mcr.microsoft.com`? If not, the image should be pulled into the base template before it gets cloned.

_Answer:_

Yes, internet is provided

### 11. Seed database
Is it a `.sql` script or a `.bak`, and roughly how big? Does it stay the same for every class or change per course?

_Answer:_

Only a few mbs

### 12. Printout format
Which columns does the CSV need? Should it use `;` as the separator (so Excel opens it correctly with Swiss settings)? Would a printable HTML/PDF with one slip per student help more than a raw CSV?

_Answer:_

A csv is enough with ; as an operator. The columns are firstname, name, ip (derived from the docker host), port, username (`sa`) and password