# ICT-BZ DB Server

> **How to use it:** see [USAGE.md](USAGE.md).

On this server we run our database servers for the M106 course.

In the course, the students learn to perform several actions, like creating/destroying dbs, creating tables, importing databases and making CRUD statements. For this, every student needs their own database.
Before this project, they would install MSSQL Express on their local machine, but this was too cumbersome.

This project aims to provide one off servers for the course for each student (a course lasts only two weeks).

## Preferred setup

1. I clone this repository onto a virtual machine accessible from the course network
2. I run a script and provide it a json with the users in the class  (and the instructor)
3. The script automatically creates a docker instance of mssql express with a generated username (based on the student name), a generated password and a dedicated port
4. The username, ports and passwords are stored in a .csv file to print out the account data for the students
5. After the course is done, I simple stop and remove all containers so the server is ready for the next class

## Special requirements

- There needs to be an easy way to completely reset a database in case a student messes it up (without interrupting the work of others)
- If possible, the ressources provided to each docker container should be optinally restrictable (based upon testing the load on the server)
- Optionally, there is an option to only create the containers for a subset (student 1-8, inclusive) of the class. This is in case of big classes where we want to split the containers over multiple vms
- Optionally, an sql script (with an import of a test database) should be imported on each creation of the container (so that one database is already in place)

## Script/Environment requirements

- The docker host runs on a ubuntu vm with ressources yet to be defined
- This base host gets cloned and assigned a new ip for each course (done manually)
- The script can be written in python, golang or node, depending on whats best
    - The script should be a bit resistent to version changes so that a new version of the language does not break the script.
- Routing/firewall rules get defined manually
- The docker containers should be isolated from each others

## Testing

Testing will mostly be done manually.

For a load test (coming in a next phase) we will scan the course material and build a script which fires the queries from the lessons with some delay, one after another. The script will then, in parallel for each student, loop over those queries.
This is to simulate the load which could occur on the server to determine how many ressources the virtual machine needs to get and to check wether all actions required for the course can be done on the new server.