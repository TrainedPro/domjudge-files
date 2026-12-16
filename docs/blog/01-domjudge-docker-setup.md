# Setting Up DomJudge with Docker: A Complete Guide

_Everything you need to run your own competitive programming judge, from zero to a working DomJudge instance._

---

> **TL;DR: Already know Docker?** Clone the [domjudge-files repo](https://github.com/TrainedPro/domjudge-files), run `chmod +x domjudge.sh && sudo ./domjudge.sh`, and you'll have DomJudge running in minutes. The repo also includes a sample problem and demo contest files. The rest of this post explains what the script does and how to do it all manually.

---

## Table of Contents

- [What is DomJudge?](#what-is-domjudge)
- [Prerequisites](#prerequisites)
- [The Manual Setup: Steps 1 to 5](#the-manual-setup-understanding-whats-happening)
- [Step 6: Verify Everything Works](#step-6-verify-everything-works)
- [Docker Compose: The Next Step Up](#docker-compose-the-next-step-up)
- [The Automation Script](#the-automation-script)
- [Common Operations](#common-operations)
- [Troubleshooting](#troubleshooting)
- [How Docker Compares to Bare-Metal](#how-docker-compares-to-bare-metal)
- [What's Next?](#whats-next)
- [Quick Reference](#quick-reference)

---

## What is DomJudge?

[DomJudge](https://www.domjudge.org/) is the automated judging system used in ICPC World Finals, ICPC regionals, and hundreds of university contests worldwide. Teams submit code through a web interface, and DomJudge compiles it, runs it against secret test data, checks the output, and displays results on a live scoreboard.

The system has three main components:

1. **DOMserver**: the web application (PHP/nginx) that teams, jury, and admins interact with
2. **MariaDB**: the database storing everything: problems, teams, submissions, verdicts
3. **Judgehosts**: daemon processes that pull submissions from the DOMserver, compile and execute them inside sandboxed environments, and report verdicts back

In production (ICPC regionals), these typically run on dedicated hardware with bare-metal installations. For university practice, lab sessions, and smaller contests, **Docker is the way to go**: you get the exact same judging behavior without the nightmare of configuring nginx, PHP, FPM pools, sudoers files, and chroot environments by hand.

---

## Prerequisites

### Operating System

You need a **Linux machine**. Ubuntu 22.04 or later is recommended, but any modern Debian-based distro will work. DomJudge can technically run on macOS/Windows through Docker Desktop (their Linux VMs handle cgroups automatically), but Linux is the only platform you'll encounter in contest environments.

### Docker & Docker Compose

If you already have Docker installed, skip to [Cgroup Configuration](#cgroup-configuration). If not:

```bash
# Install Docker using the official convenience script
curl -fsSL https://get.docker.com | sudo sh
```

Verify the installation:

```bash
docker --version          # Should show Docker 24+
docker compose version    # Should show Docker Compose v2+
```

> **Note on permissions:** Throughout this guide, we use `sudo` with Docker commands. You _can_ add your user to the `docker` group to avoid `sudo`, but running Docker without `sudo` effectively gives your user root-equivalent access to the host machine. For a contest server, `sudo` is the safer choice.

If `docker compose` (with a space, not a hyphen) doesn't work, install the compose plugin:

```bash
sudo apt install docker-compose-plugin
```

### Cgroup Configuration

This is the **#1 thing that trips people up** and the most common reason judgehosts fail to start.

### What are cgroups and why does DomJudge need them?

Linux Control Groups (cgroups) are a kernel feature for isolating and limiting resources for processes. DomJudge uses them for three critical things:

1. **Accurate memory measurement**: Traditional `ulimit` doesn't work well with languages like Java that reserve large amounts of memory they never actually use. Cgroups measure _actually allocated_ memory, which is what you want for memory-limit verdicts.
2. **Network isolation**: Cgroups restrict network access so submitted programs can't phone home, download the test data, or communicate with other processes.
3. **CPU binding**: Each judgedaemon can be pinned to a specific CPU core for consistent timing, and you can run multiple judgedaemons on a multi-core machine.

### cgroup v2 (recommended)

Most modern distros (Ubuntu 22.04+) default to **cgroup v2**. As of DomJudge 9.0.0, cgroup v2 is fully supported and is the recommended setup. You just need two things:

1. **Kernel 5.19+** (or 6.0+): required for `memory.peak` reporting that DomJudge uses for memory-limit verdicts
2. **`--cgroupns=host`** flag on judgehost containers (or `cgroup: host` in Docker Compose): shares the host's cgroup namespace with the container

**Quick check:**

```bash
# Check kernel version (need 5.19+)
uname -r

# Check cgroup version (should say "cgroup2fs")
stat -fc %T /sys/fs/cgroup
```

If you see `cgroup2fs` and your kernel is 5.19+, you're good. Just make sure to include `--cgroupns=host` (or `cgroup: host` in Compose) when starting judgehosts. That's it.

> **We tested this on kernel 6.17.0**: cgroup v2 works out of the box with `--cgroupns=host`. No GRUB changes, no kernel parameters, no reboot.

### cgroup v1 (legacy fallback)

> **Note:** DomJudge has removed cgroup v1 support from the main source tree as of late 2025. The Docker images still work with v1 for now, but this fallback will eventually be removed. Use cgroup v2 if at all possible.

If your kernel is older than 5.19, or your system is stuck on cgroup v1 for other reasons, you need to add kernel boot parameters to GRUB:

```bash
# Check your current GRUB line
cat /etc/default/grub | grep GRUB_CMDLINE_LINUX_DEFAULT
```

Add these three parameters inside the quotes:

```
GRUB_CMDLINE_LINUX_DEFAULT="quiet splash cgroup_enable=memory swapaccount=1 systemd.unified_cgroup_hierarchy=0"
```

- **`cgroup_enable=memory`**: Enables the memory cgroup controller
- **`swapaccount=1`**: Enables swap usage tracking
- **`systemd.unified_cgroup_hierarchy=0`**: Forces cgroup v1 mode

Then apply:

```bash
sudo nano /etc/default/grub
sudo update-grub
sudo reboot
```

With cgroup v1, you do **not** need `--cgroupns=host`. Judgehosts will work with just `--privileged` and the cgroup mount.

---

## The Manual Setup: Understanding What's Happening

Before we get to the automation script, let's walk through the Docker setup step by step. Understanding each piece will save you hours of debugging when something goes wrong.

### Step 1: Create a Docker Network

DomJudge's containers need to talk to each other. We create an isolated Docker network for them:

```bash
sudo docker network create domjudge
```

### Step 2: Start MariaDB

DomJudge stores everything in a MariaDB database: problems, teams, submissions, verdicts, contest configuration.

```bash
sudo docker run -d \
    --name mariadb \
    --network domjudge \
    -p 127.0.0.1:13306:3306 \
    -v mariadb-data:/var/lib/mysql \
    -e MYSQL_ROOT_PASSWORD=rootpw \
    -e MYSQL_USER=domjudge \
    -e MYSQL_PASSWORD=djpw \
    -e MYSQL_DATABASE=domjudge \
    --restart unless-stopped \
    mariadb:latest \
    --max-connections=1000 --innodb_snapshot_isolation=OFF --max-allowed-packet=512M
```

Let's break this down:

- **`--name mariadb`**: Container name (other containers reference this)
- **`--network domjudge`**: Joins our isolated network
- **`-p 127.0.0.1:13306:3306`**: Exposes DB on port 13306 to this machine only (for database tools, optional). Keep the `127.0.0.1` part: without it, anyone on your network can reach the database
- **`-v mariadb-data:/var/lib/mysql`**: Persistent volume, so your data survives container restarts
- **`-e MYSQL_*`**: Database credentials. The DOMserver will use these to connect. `rootpw` and `djpw` are examples, so pick your own and use the same values in Step 3
- **`--max-connections=1000`**: DomJudge opens many connections during active contests
- **`--innodb_snapshot_isolation=OFF`**: Prevents deadlocks that can occur with concurrent judging
- **`--max-allowed-packet=512M`**: Lets DomJudge store large test cases. The MariaDB default is only 16 MB

Wait for MariaDB to initialize (about 10 to 20 seconds):

```bash
# Check if it's healthy
sudo docker logs mariadb 2>&1 | tail -5
# Should show "mariadbd: ready for connections"
```

### Step 3: Start the DOMserver

The DOMserver is the heart of DomJudge. It runs the web interface, the REST API, and coordinates everything.

```bash
sudo docker run -d \
    --name domserver \
    --network domjudge \
    -p 80:80 \
    -e CONTAINER_TIMEZONE=Asia/Karachi \
    -e MYSQL_HOST=mariadb \
    -e MYSQL_USER=domjudge \
    -e MYSQL_PASSWORD=djpw \
    -e MYSQL_DATABASE=domjudge \
    -e MYSQL_ROOT_PASSWORD=rootpw \
    --restart unless-stopped \
    domjudge/domserver:latest
```

Key points:

- `MYSQL_HOST=mariadb`: this uses the **container name** as hostname, which Docker resolves within the network
- `-p 80:80`: the web interface will be at `http://localhost`
- `CONTAINER_TIMEZONE`: set this to your local timezone (this affects contest start/end times!)

Wait for it to initialize (about 30 to 60 seconds on first run, since it sets up the database schema):

```bash
# Watch the logs
sudo docker logs -f domserver
# Wait until you see "nginx: ready" or "fpm is running"
# Press Ctrl+C to stop watching
```

### Step 4: Extract Credentials

DomJudge generates two critical passwords during setup. You need to extract them from inside the container:

**Admin password** (for logging into the web interface):

```bash
sudo docker exec domserver cat /opt/domjudge/domserver/etc/initial_admin_password.secret
```

This outputs a random password string. **Save this. You'll need it to log in.** Do it now: if the container is ever recreated (for example by `docker compose down` and `up`), these files are filled with new random passwords that do not work, while the original ones stay valid.

**Judgehost API password** (for judgehosts to authenticate with the DOMserver):

```bash
sudo docker exec domserver cat /opt/domjudge/domserver/etc/restapi.secret
```

This outputs a line like:

```
default    http://localhost/api    judgehost    <judgehost-password>
```

The 4th column (shown here as `<judgehost-password>`) is the judgehost password. **Save this. You'll need it for the judgehosts.**

### Step 5: Start Judgehosts

Each judgehost compiles and runs submissions in a sandbox. You can run as many as you want. One per CPU core is a good rule of thumb.

```bash
# Extract the judgehost password (4th column from restapi.secret)
JUDGE_PASS=$(sudo docker exec domserver cat /opt/domjudge/domserver/etc/restapi.secret | grep -v '^#' | tail -1 | awk '{print $4}')
# Start judgehost 0
sudo docker run -d \
    --name judgehost-0 \
    --network domjudge \
    --privileged \
    --cgroupns=host \
    --hostname judgehost \
    -v /sys/fs/cgroup:/sys/fs/cgroup \
    -e DAEMON_ID=0 \
    -e CONTAINER_TIMEZONE=Asia/Karachi \
    -e DOMSERVER_BASEURL=http://domserver/ \
    -e JUDGEDAEMON_PASSWORD=$JUDGE_PASS \
    --restart unless-stopped \
    domjudge/judgehost:latest
# Start judgehost 1 (same thing, different ID and name)
sudo docker run -d \
    --name judgehost-1 \
    --network domjudge \
    --privileged \
    --cgroupns=host \
    --hostname judgehost \
    -v /sys/fs/cgroup:/sys/fs/cgroup \
    -e DAEMON_ID=1 \
    -e CONTAINER_TIMEZONE=Asia/Karachi \
    -e DOMSERVER_BASEURL=http://domserver/ \
    -e JUDGEDAEMON_PASSWORD=$JUDGE_PASS \
    --restart unless-stopped \
    domjudge/judgehost:latest
```

Critical flags explained:

- **`--privileged`**: Required for the judgehost to create cgroup sandboxes inside the container
- **`--cgroupns=host`**: Shares the host's cgroup namespace (required for cgroup v2)
- **`-v /sys/fs/cgroup:/sys/fs/cgroup`**: Mounts the host's cgroup filesystem so the container can use it
- **`DAEMON_ID`**: Unique ID for each judgehost (0, 1, 2, ...)
- **`DOMSERVER_BASEURL`**: Internal URL. Uses `domserver` (the container name), not `localhost`
- **`JUDGEDAEMON_PASSWORD`**: The API password we extracted in Step 4

Verify they're running:

```bash
sudo docker ps --filter "name=judgehost" --format "table {{.Names}}\t{{.Status}}"
```

Expected output:

```
NAMES         STATUS
judgehost-1   Up 30 seconds
judgehost-0   Up 45 seconds
```

If a judgehost immediately exits, check its logs:

```bash
sudo docker logs judgehost-0
```

If you see a cgroup-related error, make sure your containers have `--cgroupns=host` and your kernel is 5.19+. Run `./domjudge.sh --check` for diagnostics, or see [Cgroup Configuration](#cgroup-configuration).

---

## Step 6: Verify Everything Works

### Access the Web Interface

1. Open **[http://localhost](http://localhost)** in your browser
2. Click **Log in** (top right)
3. Enter username `admin` and the password from Step 4
4. You're now in the **Jury Dashboard**

### Check the Config Checker

Click **Config checker** in the admin sidebar. DomJudge will validate your configuration and flag any issues. On a fresh install, you'll typically see:

- ⚠️ "No active contest": Normal, we haven't created one yet
- ✅ Judgehosts connected: Confirms your judgehosts are talking to the DOMserver
- ✅ Database OK

### Verify Judgehosts in the UI

Navigate to **Jury → Judgehosts**. You should see your judgehosts listed (e.g., `judgehost-0`, `judgehost-1`) with status "active" and a recent "last poll time" (within the last few seconds).

### Key URLs

- **`http://localhost`**: Public landing page
- **`http://localhost/jury`**: Jury dashboard (requires admin login)
- **`http://localhost/team`**: Team submission interface
- **`http://localhost/public`**: Public scoreboard
- **`http://localhost/api`**: REST API (used by judgehosts and tools)

---

## Docker Compose: The Next Step Up

Running individual `docker run` commands works, but it's tedious. Docker Compose lets you define all containers in a single YAML file and manage them together.

Here's a minimal `docker-compose.yml` for DomJudge with 2 judgehosts:

```yaml
# docker-compose.yml

networks:
  domjudge:
    name: domjudge

services:
  mariadb:
    container_name: mariadb
    image: mariadb:latest
    networks: [domjudge]
    ports: ["127.0.0.1:13306:3306"]
    restart: unless-stopped
    volumes:
      - mariadb-data:/var/lib/mysql
    environment:
      MYSQL_ROOT_PASSWORD: rootpw
      MYSQL_USER: domjudge
      MYSQL_PASSWORD: djpw
      MYSQL_DATABASE: domjudge
    command: --max-connections=1000 --innodb_snapshot_isolation=OFF --max-allowed-packet=512M
    healthcheck:
      test: ["CMD", "healthcheck.sh", "--connect", "--innodb_initialized"]
      interval: 10s
      timeout: 5s
      retries: 5

  domserver:
    container_name: domserver
    image: domjudge/domserver:latest
    networks: [domjudge]
    ports: ["80:80"]
    restart: unless-stopped
    depends_on:
      mariadb:
        condition: service_healthy
    environment:
      CONTAINER_TIMEZONE: Asia/Karachi
      MYSQL_HOST: mariadb
      MYSQL_USER: domjudge
      MYSQL_DATABASE: domjudge
      MYSQL_PASSWORD: djpw
      MYSQL_ROOT_PASSWORD: rootpw

  judgehost-0:
    container_name: judgehost-0
    image: domjudge/judgehost:latest
    privileged: true
    hostname: judgehost
    cgroup: host
    networks: [domjudge]
    depends_on: [domserver]
    volumes:
      - /sys/fs/cgroup:/sys/fs/cgroup
    environment:
      DAEMON_ID: 0
      CONTAINER_TIMEZONE: Asia/Karachi
      DOMSERVER_BASEURL: http://domserver/
      JUDGEDAEMON_PASSWORD: ${JUDGEHOST_PASSWORD}
    restart: unless-stopped

  judgehost-1:
    container_name: judgehost-1
    image: domjudge/judgehost:latest
    privileged: true
    hostname: judgehost
    cgroup: host
    networks: [domjudge]
    depends_on: [domserver]
    volumes:
      - /sys/fs/cgroup:/sys/fs/cgroup
    environment:
      DAEMON_ID: 1
      CONTAINER_TIMEZONE: Asia/Karachi
      DOMSERVER_BASEURL: http://domserver/
      JUDGEDAEMON_PASSWORD: ${JUDGEHOST_PASSWORD}
    restart: unless-stopped

volumes:
  mariadb-data: {}
```

If you followed the manual steps above, remove those containers and their network first, because Compose uses the same names:

```bash
sudo docker rm -f judgehost-0 judgehost-1 domserver mariadb
sudo docker network rm domjudge
```

Compose creates its own database volume, so this is a fresh install with **new passwords**. The ones from Step 4 will not work here. Start the database and the DOMserver first, from the folder that holds `docker-compose.yml` (a warning that `JUDGEHOST_PASSWORD` is not set is fine at this point):

```bash
sudo docker compose up -d mariadb domserver
```

Wait about a minute, then read the new admin password and the new judgehost password (4th column):

```bash
sudo docker exec domserver cat /opt/domjudge/domserver/etc/initial_admin_password.secret
sudo docker exec domserver cat /opt/domjudge/domserver/etc/restapi.secret
```

Create a `.env` file next to `docker-compose.yml` with the judgehost password:

```bash
JUDGEHOST_PASSWORD=<paste the new judgehost password>
```

Run `chmod 600 .env` so other users on the machine cannot read it. Then start the rest. Run all `docker compose` commands from this same folder (the script in the next section keeps its compose file in `docker/`, so run `cd docker` first there):

```bash
# Start everything
sudo docker compose up -d
# Check status
sudo docker compose ps
# Stop everything (preserves data)
sudo docker compose down
# Nuclear reset (deletes ALL data)
sudo docker compose down --volumes
```

All examples here use the `latest` images. I tested this series on DomJudge 9.0.2, so for a real contest, pin the version: use `domjudge/domserver:9.0.2` and `domjudge/judgehost:9.0.2`, and always keep the two on the same version.

The `depends_on` with `condition: service_healthy` makes the DOMserver wait for MariaDB to be fully ready before starting, so there are no more timing issues.

---

## The Automation Script

After doing this a few times, I wrote a script that automates the entire process. You can grab it from the [domjudge-files repo](https://github.com/TrainedPro/domjudge-files):

```bash
git clone https://github.com/TrainedPro/domjudge-files.git
cd domjudge-files
chmod +x domjudge.sh
sudo ./domjudge.sh
```

The repo includes the script, a verified sample problem (`hello/`), and demo contest configuration files. Here's what the script handles:

- **Cgroup diagnostics**: detects v1/v2, checks kernel params, tells you exactly what to fix
- **Auto-detecting CPU cores**: creates one judgehost per core
- **Password extraction**: pulls admin and judgehost passwords automatically
- **Compose file generation**: generates `docker-compose.yml` for any number of judgehosts
- **Credential management**: saves passwords to a `.credentials` file
- **Health checks**: shows status of all containers with color-coded output
- **Clean reset**: wipes everything with `--reset` (with `--force` to skip confirmation)

### Usage

```bash
# Make executable
chmod +x domjudge.sh
# Start DomJudge (auto-detects cores for judgehost count)
sudo ./domjudge.sh
# Start with a specific number of judgehosts
sudo ./domjudge.sh -n 4
# Check cgroup setup without starting anything
sudo ./domjudge.sh --check
# View container status and credentials
sudo ./domjudge.sh --status
# Stop all containers (data preserved)
sudo ./domjudge.sh --down
# Full reset: delete everything
sudo ./domjudge.sh --reset
# Full reset without typing 'yes'
sudo ./domjudge.sh --reset --force
```

### What it does behind the scenes

1. Checks Docker is installed and the daemon is running
2. Runs cgroup diagnostics. If something's wrong, prints the exact GRUB line you need
3. Creates a `docker/` directory with `.env` (passwords, timezone) and `docker-compose.yml`
4. Starts MariaDB and waits for it to be healthy
5. Starts DOMserver and waits for initialization
6. Extracts the admin and judgehost passwords from inside the container
7. Updates `.env` with the real judgehost password
8. Starts all judgehosts
9. Prints credentials and a status summary

The script is idempotent: if DomJudge is already running, it just ensures the right number of judgehosts are up. It won't recreate the database or reset passwords.

---

## Common Operations

### Changing the Port

If port 80 is already in use (by Apache, nginx, etc.):

```bash
# Find what's using port 80
sudo lsof -i :80
# Option 1: Stop the conflicting service
sudo systemctl stop apache2
# Option 2: Edit the compose file
# Change "80:80" to "8080:80" in docker-compose.yml
# Then access DomJudge at http://localhost:8080
```

### Changing the Timezone

If you use the script, open `docker/.env` with `sudo nano docker/.env` and change this line:

```
TIMEZONE=Asia/Karachi
```

If you wrote your own compose file, change every `CONTAINER_TIMEZONE` in it instead.

Then restart, from the folder that holds `docker-compose.yml`:

```bash
sudo docker compose down && sudo docker compose up -d
```

### Resetting the Admin Password

If you've lost the admin password or changed it and forgotten it, you can reset it from inside the container:

```bash
# Reset admin password (generates a new random one)
sudo docker exec domserver /opt/domjudge/domserver/webapp/bin/console domjudge:reset-user-password admin
```

This prints a new password. Save it and use it to log in.

### Fixing the Judgehost Password

If your judgehosts can't authenticate (you'll see `403 Forbidden` or `401 Unauthorized` in their logs), the password in your `.env` file doesn't match what's in the database.

**Option 1: Reset via CLI**

```bash
sudo docker exec domserver /opt/domjudge/domserver/webapp/bin/console domjudge:reset-user-password judgehost
```

This prints a new password. Update your `.env` file with the new value:

```bash
# Edit .env (in docker/ if using the script)
sudo nano docker/.env
# Change JUDGEHOST_PASSWORD=<new password>
```

Then restart the judgehosts, from the folder that holds `docker-compose.yml`:

```bash
sudo docker compose down && sudo docker compose up -d
```

**Option 2: Change via the web panel**

1. Go to **`http://localhost/jury/users`** (or directly `http://localhost/jury/users/2`, because the judgehost user is usually ID 2)
2. Click the **judgehost** user
3. Click **Edit**
4. Enter a new password
5. **Press Save** (don't forget this!)
6. Update your `.env` file with the same password you just set
7. Restart judgehosts: `sudo docker compose down && sudo docker compose up -d`

### Viewing Container Logs

```bash
# DOMserver logs (web server, API)
sudo docker logs domserver --tail 50
# Judgehost logs (compilation, execution)
sudo docker logs judgehost-0 --tail 50
# Follow logs in real-time
sudo docker logs -f judgehost-0
```

---

## Troubleshooting

### Judgehosts Keep Restarting

**Cause:** Almost always a cgroup issue.

```bash
# Check the error
sudo docker logs judgehost-0
# If you see "cgroup" in the error, check your setup:
./domjudge.sh --check
# Or manually:
stat -fc %T /sys/fs/cgroup          # Should say "cgroup2fs"
sudo docker inspect judgehost-0 --format '{{.HostConfig.CgroupnsMode}}'  # Should say "host"
```

**Fix:** Make sure your judgehost containers have `--cgroupns=host` (or `cgroup: host` in Docker Compose) and that your kernel is 5.19+. If you're on an older kernel stuck on cgroup v1, add `cgroup_enable=memory swapaccount=1 systemd.unified_cgroup_hierarchy=0` to your GRUB line (see [Cgroup Configuration](#cgroup-configuration)), run `sudo update-grub`, and **reboot**.

### Judgehosts Show 401/403 Errors

**Cause:** Password mismatch between your `.env` file and the DomJudge database.

```bash
# Check the judgehost logs for auth errors
sudo docker logs judgehost-0 | head -20
```

**Fix:** See [Fixing the Judgehost Password](#fixing-the-judgehost-password) in Common Operations above.

### "Cannot connect to Docker daemon"

```bash
# Make sure Docker is running
sudo systemctl start docker
# Verify
sudo docker ps
```

### Admin Password Not Found

The container may still be initializing (first run takes 30 to 60 seconds):

```bash
# Wait and try again
sleep 30
sudo docker exec domserver cat /opt/domjudge/domserver/etc/initial_admin_password.secret
# Or check saved credentials (if using the script)
sudo cat docker/.credentials
```

### Port Conflict

```bash
# Find what's using your port
sudo lsof -i :80
# Kill it or change DomJudge's port (see "Changing the Port" above)
```

---

## How Docker Compares to Bare-Metal

For context, here's what the _manual_ bare-metal DomJudge install requires (all of which Docker handles for you):

- **Install MariaDB, configure users and databases** → `mariadb:latest` image handles this
- **Install nginx + PHP 8.1+ with 8 PHP extensions** → Built into `domjudge/domserver` image
- **Build DomJudge from source (`./configure && make`)** → Pre-built in the Docker image
- **Configure FPM pools, nginx vhosts, PHP settings** → Pre-configured in the image
- **Create runner users, configure sudoers** → Handled by `--privileged` flag
- **Build a chroot environment (`dj_make_chroot`)** → Built into `domjudge/judgehost` image
- **Configure `restapi.secret` on every judgehost** → Passed as environment variable

The tradeoff: Docker gives you less granular control over PHP settings, nginx tuning, etc. For university-level contests (50 to 200 teams), this doesn't matter. For ICPC regionals (1000+ submissions/hour), you'd want bare-metal with dedicated judgehost machines.

**How big must the server be?** Every request needs a PHP worker, which uses about 70 MiB of memory. The Docker image starts 40 workers, no matter how much memory you have. For a large contest, raise `FPM_MAX_CHILDREN` on the `domserver` container to at most free memory divided by 70 MiB (16 GiB gives about 220), and keep MariaDB's `max_connections` above that number.

**Clocks:** if judgehosts run on other machines, keep the clocks in sync (`timedatectl` should say `System clock synchronized: yes`). Clocks that differ can cause judgehost errors.

---

## What's Next?

DomJudge is now running and ready to host a contest. You'll need to configure a contest, create teams, and add problems. Check the [domjudge-files repo](https://github.com/TrainedPro/domjudge-files) for sample files and updates.

In the **next blog post**, we'll cover people: teams, users, roles, and how to create accounts for a whole class at once. After that come problems, your first contest, and contest day.

---

## Quick Reference

- **`sudo docker compose up -d`**: Start all containers
- **`sudo docker compose down`**: Stop all containers (keeps data)
- **`sudo docker compose down --volumes`**: Stop and delete all data
- **`sudo docker compose ps`**: Show container status
- **`sudo docker logs <container>`**: View container logs
- **`sudo docker exec domserver cat /opt/domjudge/domserver/etc/initial_admin_password.secret`**: Get admin password (only right after the first start)

**With the automation script:**

- **`sudo ./domjudge.sh`**: Start everything (auto-detect cores)
- **`sudo ./domjudge.sh -n 4`**: Start with 4 judgehosts
- **`sudo ./domjudge.sh --check`**: Diagnose cgroup setup
- **`sudo ./domjudge.sh --status`**: Show health + credentials
- **`sudo ./domjudge.sh --down`**: Stop all containers
- **`sudo ./domjudge.sh --reset --force`**: Delete everything and start fresh

---

The primary motivation for this guide is my university juniors, who I hope will learn from this and actually use the system effectively to help students learn and compete. This guide took roughly 3 months of figuring things out (debugging cgroup issues, testing across different kernels and distros, verifying every flag and configuration option) and another 3 to 6 months of writing bits and pieces between university and contest prep before finally compiling it all into one place. The DomJudge documentation is thorough but scattered, and a lot of the Docker-specific gotchas (cgroup v1 vs v2, kernel params, judgehost timing) aren't documented anywhere in a simple, straightforward way. I wanted a single resource that covers everything from zero to a working instance, so nobody else has to piece it together the way I did.

If this saved you some time, I'd love to hear about it. Drop a comment with what you're using DomJudge for, or if you ran into something this guide didn't cover. And if you hit any issues with the script or the setup, [open an issue on GitHub](https://github.com/TrainedPro/domjudge-files/issues) so we can fix it for everyone.
