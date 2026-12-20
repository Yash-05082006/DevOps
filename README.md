# DevOps 1 End-Term Project

This project is for DevOps 1 (STDE202). Its objective is to deploy a simple web application on Ubuntu 24.04 and document how to install, run, secure, monitor, and troubleshoot it.

## Run locally

From the project directory, use the existing `.venv`. If you are setting up a new checkout, create it first with `python3 -m venv .venv`.

```bash
.venv/bin/python -m pip install -r app/requirements.txt
.venv/bin/gunicorn --chdir app --bind 127.0.0.1:5000 app:app
```

In another terminal, check the welcome page, the JSON health response, and the listening port.

```bash
curl -i http://127.0.0.1:5000/
curl -i http://127.0.0.1:5000/health
ss -ltn 'sport = :5000'
```

Both routes should return HTTP 200. The health response should be `{"status":"healthy"}`. Press Ctrl+C in the Gunicorn terminal when finished.

To change the welcome page title, copy the example settings and start Gunicorn again. Edit `APP_TITLE` in the local file as needed.

```bash
cp -n configs/app.env.example configs/app.env
set -a
source configs/app.env
set +a
.venv/bin/gunicorn --chdir app --bind 127.0.0.1:5000 app:app
```

## Server deployment

See [server preparation](docs/phase-3-server-preparation.md) for the deployment directory, service account, and permissions.

The systemd service runs Gunicorn as `webapp` from a separate virtual environment under `/opt/devops`. It loads `/opt/devops/app.env` and listens on `127.0.0.1:5000`. See [deployment with Gunicorn and systemd](docs/phase-4-deployment.md) for the installation commands and verification results.

### Nginx reverse proxy

After [enabling the Nginx site](docs/phase-5-nginx.md), open [the welcome page](http://devops.localhost/) or [the health endpoint](http://devops.localhost/health). Requests go from the browser to Nginx on port 80, then to Gunicorn and Flask at `127.0.0.1:5000`. The deployed welcome page title comes from `APP_TITLE` in `/opt/devops/app.env`.

### Networking and server security

SSH uses public key authentication. UFW allows inbound TCP ports 22, 80, and 443. Port 443 is reserved for future HTTPS, and Gunicorn is reachable on loopback only. See the [SSH and firewall guide](docs/phase-6-security.md) for the verification results and WSL NAT limits.

## Health monitoring

Run `./scripts/monitor.sh` from WSL to check CPU, memory, disk, and application health through Nginx. The script prints timestamped results and appends them to `logs/monitor.log`. See the [monitoring guide](docs/phase-7-monitoring.md) for threshold overrides and verification results.

## Automated setup

`scripts/setup.sh` deploys the application on Ubuntu 24.04, sets up Nginx, and applies SSH and UFW settings from a verified key login. Deployment and security setup were each verified twice on WSL. Fresh VM testing is still pending. See the [setup guide](docs/phase-8-setup.md) for the procedure and results. Use `./scripts/setup.sh --check` to verify an existing deployment without sudo.

## Troubleshooting

Start with the live checks below when the site is unavailable. For an Nginx 502, check whether Gunicorn is listening on port 5000 and inspect its journal before changing Nginx. The [failure recovery guide](docs/phase-9-troubleshooting.md) shows this diagnosis with actual outputs.

```bash
./scripts/setup.sh --check
systemctl status nginx.service webapp.service --no-pager
ss -ltn '( sport = :80 or sport = :5000 )'
journalctl -u webapp.service -n 15 --no-pager
```

## Planned work

- Verify the automated setup on a fresh Ubuntu 24.04 VM using the [fresh VM evidence checklist](docs/phase-8-setup.md#fresh-vm-evidence-checklist).

## Git workflow and release

The [Git workflow guide](docs/phase-10-git-workflow.md) records both pull requests, the README conflict and its resolution, and the `v1.0` release checks.

## Project structure

| Path | Purpose |
| --- | --- |
| `app/` | Flask application code |
| `scripts/` | Server setup and monitoring scripts |
| `configs/` | Service and reverse proxy configuration |
| `docs/` | Verification notes, troubleshooting, and the final report |
