# DevOps 1 End-Term Project

A small Flask application for DevOps 1 (STDE202). The project shows how to deploy a web service on Ubuntu 24.04, manage it with systemd, protect inbound access, monitor health, and recover from a failed application process.

```mermaid
flowchart LR
    Client["Browser or curl"] -->|"HTTP over TCP port 80"| Nginx["Nginx reverse proxy"]
    Nginx -->|"HTTP over loopback, port 5000"| Gunicorn["Gunicorn as webapp"]
    Gunicorn -->|"WSGI"| Flask["Flask: / and /health"]
    Systemd["systemd"] -->|"Starts and supervises"| Gunicorn
    Monitor["monitor.sh"] -->|"GET /health"| Nginx
```

| Path | Contents |
| --- | --- |
| `app/` | Flask routes, HTML template, and pinned Flask and Gunicorn versions |
| `configs/` | systemd unit, Nginx site, SSH settings, and example environment |
| `scripts/` | Bash setup and monitoring |
| `docs/` | Phase guides, verification evidence, and the assignment report |

## Run in development

From the checkout, create or reuse the local virtual environment. Port 5001 keeps the development run separate from the deployed Gunicorn listener.

```bash
python3 -m venv .venv
.venv/bin/python -m pip install -r app/requirements.txt
test -e configs/app.env || cp configs/app.env.example configs/app.env
set -a
source configs/app.env
set +a
.venv/bin/gunicorn --chdir app --bind 127.0.0.1:5001 --no-control-socket app:app
```

In another terminal, run `curl -i http://127.0.0.1:5001/` and `curl -i http://127.0.0.1:5001/health`. Both should return HTTP 200. Press Ctrl+C in the Gunicorn terminal to stop the development run.

## Deploy on Ubuntu 24.04

Follow the [setup guide](docs/phase-8-setup.md) from an administrator account. Run `sudo ./scripts/setup.sh --deploy` to install missing packages and set up `/opt/devops`, the separate virtual environment, systemd, and Nginx. Root owns the deployed code and dependencies. The locked `webapp` account can read and run the application. systemd loads `/opt/devops/app.env`, where `APP_TITLE` sets the page title.

Fresh Ubuntu 24.04.5 VM tests verified deployment, repeat execution, and access from outside the guest. The [verification record](docs/phase-11-verification.md#fresh-ubuntu-vm-and-report-checks) includes the results for the original release and the refined installer.

Verify a key login from a separate SSH session, then run `sudo ./scripts/setup.sh --secure "$SSH_CONNECTION"` from that session. The script checks that SSH accepted a public key before applying the policy. UFW denies incoming traffic by default, allows outgoing traffic, and allows inbound TCP ports 22, 80, and 443. Port 443 has no HTTPS listener. See the [SSH and firewall guide](docs/phase-6-security.md) for commands and WSL NAT limits.

## Verify and monitor

On the deployed host, run:

```bash
./scripts/setup.sh --check
curl --resolve devops.localhost:80:127.0.0.1 -i http://devops.localhost/health
ss -ltn '( sport = :22 or sport = :80 or sport = :443 or sport = :5000 )'
ping -c 2 1.1.1.1
dig github.com A
./scripts/monitor.sh
```

Open the [welcome page](http://devops.localhost/) or the [health endpoint](http://devops.localhost/health) from the WSL host with localhost forwarding. The health route returns `{"status":"healthy"}`. From another machine, use the server IP in the curl command's `--resolve` value to preserve the Nginx site name.

The [monitor](docs/phase-7-monitoring.md) checks CPU, memory, disk, and HTTP health. Defaults are 80% CPU, 80% memory, and 85% disk. It appends timestamped results to `logs/monitor.log`.

For an HTTP 502, inspect `systemctl status webapp.service`, `journalctl -u webapp.service`, port 5000, and `/var/log/nginx/devops-error.log`. The [recovery guide](docs/phase-9-troubleshooting.md) records a controlled outage and the checks that confirmed recovery.

## Git and assignment evidence

The [Git workflow guide](docs/phase-10-git-workflow.md) records both merged feature pull requests, the README conflict resolution, and the annotated `v1.0` tag. See the [assignment checklist](docs/phase-11-verification.md) for verification by requirement and the [Word report](docs/devops-end-term-report.docx) for the submission document.
