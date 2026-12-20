# Phase 4 deployment with Gunicorn and systemd

Gunicorn uses a separate virtual environment at `/opt/devops/.venv` and listens on `127.0.0.1:5000`. systemd reads `/opt/devops/app.env` as root and passes the settings to Gunicorn. The service runs as `webapp:webapp`. Root manages the code, configuration, and dependencies.

## Preflight

Before deployment, `webapp` existed with UID `999` and GID `989`. The deployment directory was `root:webapp` with mode `0750`. systemd reported `LoadState=not-found` for `webapp.service` and `ss -ltn 'sport = :5000'` showed no listener.

## Install and start

Run this block once in the WSL terminal. If a command fails, share its output before retrying.

```bash
(
  set -eu
  cd /home/yash06/DevOps
  sudo test -f /opt/devops/app/requirements.txt
  sudo test ! -e /opt/devops/.venv
  sudo test ! -e /opt/devops/app.env
  sudo test ! -e /etc/systemd/system/webapp.service

  sudo install -d -o root -g webapp -m 0750 /opt/devops/.venv
  sudo /bin/sh -ec '
    umask 022
    /usr/bin/python3 -m venv /opt/devops/.venv
    /opt/devops/.venv/bin/python -m pip --no-cache-dir install -r /opt/devops/app/requirements.txt
    /opt/devops/.venv/bin/python -m pip check
  '
  sudo install -o root -g root -m 0600 configs/app.env.example /opt/devops/app.env
  sudo install -o root -g root -m 0644 configs/webapp.service /etc/systemd/system/webapp.service
  sudo systemd-analyze verify /etc/systemd/system/webapp.service
  sudo systemctl daemon-reload
  sudo systemctl enable --now webapp.service
)
```

## Verify the running service

Run this block from a second WSL terminal after closing the terminal used to install the service. A Gunicorn main process with parent PID 1 and no terminal, shown as `?` in the `TT` column, indicates that systemd owns the process.

```bash
systemctl status webapp.service --no-pager --lines=8
systemctl is-enabled webapp.service
systemctl show webapp.service -p ActiveState -p SubState -p User -p Group -p Restart -p MainPID
ps -o user,group,pid,ppid,tty,comm -p "$(systemctl show -p MainPID --value webapp.service)"
curl -fsS -w '\nHTTP %{http_code}\n' http://127.0.0.1:5000/
curl -fsS -w '\nHTTP %{http_code}\n' http://127.0.0.1:5000/health
ss -ltn 'sport = :5000'
sudo stat -c '%a %U:%G %n' /opt/devops/.venv /opt/devops/app.env
(
  set -eu
  cd /tmp
  sudo -u webapp -- test -x /opt/devops/.venv/bin/gunicorn
  sudo -u webapp -- test -r /opt/devops/app/app.py
  writable=$(sudo -u webapp -- find /opt/devops/app /opt/devops/.venv -writable -print)
  if [ -n "$writable" ]; then
    printf 'Unexpected writable paths:\n%s\n' "$writable"
    exit 1
  fi
  echo "webapp can execute Gunicorn and cannot write to the code or virtual environment."
)
```

## Check automatic recovery

Send a failure signal to the Gunicorn main process. A different main PID, a higher restart count, and HTTP 200 show that systemd recovered the service. `is-enabled` checks boot configuration.

```bash
(
  set -eu
  old_pid=$(systemctl show -p MainPID --value webapp.service)
  old_restarts=$(systemctl show -p NRestarts --value webapp.service)
  test "$old_pid" -gt 0
  sudo systemctl kill --kill-whom=main --signal=SIGKILL webapp.service
  sleep 3
  curl -fsS --retry 3 --retry-connrefused -w '\nHTTP %{http_code}\n' http://127.0.0.1:5000/health
  new_pid=$(systemctl show -p MainPID --value webapp.service)
  new_restarts=$(systemctl show -p NRestarts --value webapp.service)
  printf 'Main PID before: %s, after: %s\n' "$old_pid" "$new_pid"
  printf 'Automatic restarts before: %s, after: %s\n' "$old_restarts" "$new_restarts"
  test "$new_pid" -gt 0
  test "$new_pid" -ne "$old_pid"
  test "$new_restarts" -gt "$old_restarts"
  systemctl is-active webapp.service
  sudo journalctl -u webapp.service -b --no-pager -n 20
)
```

## Control socket fix

The initial service was active and enabled, ran as `webapp`, and returned HTTP 200 from both routes. The journal also recorded a Gunicorn control server error because the optional socket fell back to `/nonexistent/.gunicorn/gunicorn.ctl`. The service account has `/nonexistent` as its home and cannot create that directory.

The unit now passes `--no-control-socket`. systemd manages this service, so the Gunicorn control socket is unnecessary. To update an existing installation, run:

```bash
(
  set -eu
  cd /home/yash06/DevOps
  sudo install -o root -g root -m 0644 configs/webapp.service /etc/systemd/system/webapp.service
  sudo systemd-analyze verify /etc/systemd/system/webapp.service
  sudo systemctl daemon-reload
  sudo systemctl restart webapp.service
)
```

Check the journal for the current invocation and repeat the running service and recovery checks above.

```bash
systemctl show webapp.service -p ExecStart -p ActiveState -p UnitFileState
invocation=$(systemctl show webapp.service -p InvocationID --value)
sudo journalctl -b --no-pager _SYSTEMD_INVOCATION_ID="$invocation"
```

## Verification results

The installed unit uses `--no-control-socket`. The current invocation journal shows Gunicorn starting and booting a worker, with no control socket error. The service is `active` and `enabled`. Gunicorn runs as `webapp:webapp` with parent PID `1` and no terminal. `ss` confirmed a listener on `127.0.0.1:5000`. Both routes returned HTTP 200. The welcome page showed `DevOps 1 Local Demo` from the environment file.

The systemd recovery test sent SIGKILL to main PID `8559`. The journal recorded the scheduled restart, and the main PID changed to `8656`. The automatic restart count rose from `0` to `1`. After recovery, `/health` returned HTTP 200 with `{"status":"healthy"}`.

### Earlier worker timeouts

| Journal time (UTC) | Gunicorn master | Timed out worker | Replacement worker |
| --- | --- | --- | --- |
| 18:14:22 | 8559 | 8561 | 8588 |
| 18:15:22 | 8559 | 8588 | 8613 |

Both workers timed out while reading from the client socket in Gunicorn's HTTP parser. The journal says `Error handling request (no URI read)` for both events. It does not establish which client was involved or why the read stalled. Gunicorn replaced each worker under the same master. The later curl checks returned HTTP 200 after the separate systemd recovery test.

### Permission check

An incomplete shell quotation interrupted the first check. The next attempt started under `/home/yash06`, which `webapp` cannot traverse. Running the commands directly through `sudo -u webapp` from `/tmp` resolved both issues. The permissions remained unchanged.

The corrected check confirmed that `webapp` can execute Gunicorn and read `app.py`, with no writable paths in the deployed code or virtual environment.

```text
Writable paths: <>
Permission check passed.
```
