# DomJudge Files

Everything you need to set up and run [DomJudge](https://www.domjudge.org/), the competitive programming judge used at ICPC World Finals and regionals.

## Quick Start

```bash
git clone https://github.com/TrainedPro/domjudge-files.git
cd domjudge-files
chmod +x domjudge.sh
sudo ./domjudge.sh
```

> **Prerequisites:** Linux with Docker installed and [cgroups configured](docs/blog/01-domjudge-docker-setup.md#cgroup-configuration). Run `sudo ./domjudge.sh --check` to diagnose.

## What's Included

| File / Folder | Description |
|---------------|-------------|
| `domjudge.sh` | Starts MariaDB, the DOMserver and the judgehosts with one command. `./domjudge.sh demo help` lists the demo tests |
| `docs/blog/01-domjudge-docker-setup.md` | Part 1 of the blog series: the Docker setup |
| `docs/blog/examples/part2/` | Categories, affiliations, teams and accounts to import |
| `docs/blog/examples/part3/` | Example problems with data, validators and jury solutions |
| `docs/blog/examples/part4/` | A complete small practice contest |
| `docs/blog/examples/part5/` | Contest day files, including the network lockdown script |
| `docs/blog/reference/` | Field tables for Parts 2 to 5 |

## Script Usage

```bash
sudo ./domjudge.sh                   # Start (auto-detect CPU cores for judgehosts)
sudo ./domjudge.sh -n 4              # Start with 4 judgehosts
sudo ./domjudge.sh --check           # Diagnose cgroup setup
sudo ./domjudge.sh --status          # Show health + credentials
sudo ./domjudge.sh --down            # Stop all containers (keeps data)
sudo ./domjudge.sh --reset --force   # Delete everything and start fresh
```

## Guide

**[Setting Up DomJudge with Docker](docs/blog/01-domjudge-docker-setup.md)**. Complete walkthrough: manual setup, Docker Compose, cgroup configuration, and the automation script.

## License

MIT
