# Phase 3 server preparation

The development checkout stays at `/home/yash06/DevOps`. The deployment uses copies of the application files under `/opt/devops`, so the service account does not need access to the checkout or its virtual environment.

## Preflight results

The account and directory checks on the WSL host returned:

```text
webapp user not found
webapp group not found
/opt/devops does not exist
drwxr-xr-x 755 root:root /opt
/usr/sbin/nologin is executable
```

The package database reported Python 3, pip, venv, Nginx, OpenSSH Server, UFW, dnsutils, Git, GitHub CLI, curl, iproute2, and iputils-ping as installed. systemd was PID 1. Both `nginx.service` and `ssh.socket` were active and enabled.

## Ownership plan

| Path | Owner and group | Mode | Purpose |
| --- | --- | --- | --- |
| `/opt/devops`, `app/`, `app/templates/` | `root:webapp` | `0750` | Root manages the directories. The service group can list and traverse them. |
| `app/app.py`, `app/requirements.txt`, `app/templates/index.html` | `root:webapp` | `0640` | Root can update the files. The service group has read access. |

## Setup commands

Run this once from the WSL terminal. The checks at the start stop if the account, group, or directory already exists.

```bash
(
  set -eu
  cd /home/yash06/DevOps
  if getent passwd webapp || getent group webapp ||
     [ -e /opt/devops ] || [ -L /opt/devops ]; then
    echo "Stop: webapp or /opt/devops already exists."
    exit 1
  fi
  sudo useradd --system --user-group --no-create-home \
    --home-dir /nonexistent --shell /usr/sbin/nologin webapp
  sudo install -d -o root -g webapp -m 0750 \
    /opt/devops /opt/devops/app /opt/devops/app/templates
  sudo install -o root -g webapp -m 0640 \
    app/app.py app/requirements.txt /opt/devops/app/
  sudo install -o root -g webapp -m 0640 \
    app/templates/index.html /opt/devops/app/templates/
)
```

## Verification commands

```bash
getent passwd webapp
id webapp
sudo passwd -S webapp
sudo stat -c '%a %U:%G %n' \
  /opt/devops /opt/devops/app /opt/devops/app/templates \
  /opt/devops/app/app.py /opt/devops/app/requirements.txt \
  /opt/devops/app/templates/index.html
sudo -u webapp -- /bin/sh -ec '
  for path in /opt/devops /opt/devops/app /opt/devops/app/templates; do
    test -r "$path" && test -x "$path" && test ! -w "$path" || exit 1
  done
  for path in /opt/devops/app/app.py /opt/devops/app/requirements.txt \
    /opt/devops/app/templates/index.html; do
    test -r "$path" && test ! -w "$path" || exit 1
  done
  echo "webapp can read the deployment and cannot write to it."
'
```

## Setup results

The setup and verification commands were run manually on the WSL host. The reported results were:

| Check | Result |
| --- | --- |
| Service account | `webapp`, UID `999`, primary group `webapp`, GID `989` |
| Login shell | `/usr/sbin/nologin` |
| Password status | `L` (locked) |
| Deployment directories | `/opt/devops`, `/opt/devops/app`, and `/opt/devops/app/templates` are all `root:webapp` with mode `0750`. |
| Deployed files | `app.py`, `requirements.txt`, and `templates/index.html` are all `root:webapp` with mode `0640`. |
| Access as `webapp` | Can read the deployed files and traverse the directories. Has no write access to the deployed files or directories. |
