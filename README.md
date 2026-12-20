# DevOps 1 End-Term Project

A small Flask application for DevOps 1 (STDE202). The project demonstrates deployment on Ubuntu 24.04, process supervision, network security, monitoring, failure recovery, and repeatable setup. The application serves a welcome page at `/` and reports health at `/health`.

```mermaid
flowchart LR
    Client["Browser, curl, or SSH client"] --> Ufw
    subgraph Server["Ubuntu 24.04 server"]
        Ufw["UFW inbound firewall"] -->|"HTTP TCP 80"| Nginx["Nginx reverse proxy"]
        Ufw -->|"SSH TCP 22"| Ssh["OpenSSH public key login"]
        Nginx -->|"HTTP to 127.0.0.1:5000"| Gunicorn["Gunicorn as webapp"]
        Gunicorn -->|"WSGI"| Flask["Flask: / and /health"]
        Systemd["systemd"] -.->|"Supervises"| Gunicorn
        Monitor["Bash monitor.sh"] -.->|"GET /health"| Nginx
    end
```

The firewall also permits TCP 443 for HTTPS. There is no HTTPS listener or certificate configured. Bash automates setup and monitoring. Git and GitHub preserve the change history.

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

## Deploy and secure Ubuntu 24.04

1. Run `sudo ./scripts/setup.sh --deploy` from the checkout to install required packages and configure `/opt/devops`, the deployment virtual environment, systemd, and Nginx.
2. Confirm public key login as the administrator. From that SSH session, run `sudo ./scripts/setup.sh --secure "$SSH_CONNECTION"`. The script verifies the key login before it disables password and keyboard-interactive authentication and applies UFW rules.
3. Run `./scripts/setup.sh --check` to verify the listeners and both HTTP routes.

Root owns the deployed files and dependencies. The locked `webapp` account can read and run the application. systemd loads `APP_TITLE` from `/opt/devops/app.env`. UFW denies incoming traffic by default and allows outgoing traffic. See the [setup guide](docs/phase-08-setup.md), [service guide](docs/phase-04-deployment.md), and [SSH and firewall guide](docs/phase-06-security.md).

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

The [monitor](docs/phase-07-monitoring.md) checks CPU, memory, disk, and HTTP health. Defaults are 80% CPU, 80% memory, and 85% disk. It appends timestamped results to `logs/monitor.log`.

For an HTTP 502, check whether `webapp.service` is active and port 5000 has a listener. Use `journalctl -u webapp.service` and `/var/log/nginx/devops-error.log` to confirm where the request failed. The [recovery guide](docs/phase-09-troubleshooting.md) records the controlled outage, monitor warning, startup delay, and recovery.

| Environment | Verified results |
| --- | --- |
| Existing WSL 2 deployment | Both routes returned HTTP 200. The monitor reported healthy. Prior checks verified permissions, SSH and UFW, networking, and recovery. External inbound filtering on WSL was outside the test. |
| Two clean Ubuntu 24.04.5 VMs | The original release and refined installer passed clean deployment, repeat execution, SSH and UFW checks, and HTTP access from outside the guests. |

## Git and assignment evidence

The [Git workflow guide](docs/phase-10-git-workflow.md) records both merged feature pull requests and the resolved README conflict. The annotated `v1.0` tag points to the release commit `e8c52ff`. The later Phase 11 verification commit is `da2a1ad`, and current `main` includes the documentation refinements.

See the [assignment checklist](docs/phase-11-verification.md) for evidence by requirement and the local six-page Word report at `docs/devops-end-term-report.docx` for the submission. The report is kept outside Git tracking.
