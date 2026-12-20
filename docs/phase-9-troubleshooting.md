# Phase 9 troubleshooting and failure recovery

## Healthy baseline

Before the exercise, Nginx and `webapp.service` were active, running, and enabled. Nginx PID `284` listened on port 80, and Gunicorn PID `209` listened on `127.0.0.1:5000`. Both routes through Nginx returned HTTP 200. The health route returned `{"status":"healthy"}`.

```text
[2026-12-20T05:59:55+00:00] OK CPU usage is 0% (threshold 80%).
[2026-12-20T05:59:55+00:00] OK Memory usage is 10% (threshold 80%).
[2026-12-20T05:59:55+00:00] OK Disk usage is 1% (threshold 85%).
[2026-12-20T05:59:55+00:00] OK Application is healthy (HTTP 200).
```

## Controlled failure and diagnosis

The exercise briefly stops `webapp.service` on the WSL test host while Nginx stays running. Without Gunicorn listening on port 5000, Nginx should return 502 and the monitor should warn. The block checks sudo access before stopping the service and uses an exit handler to start it again if a diagnostic command fails or the block is interrupted.

Run in a local WSL terminal. Keep the terminal open until the recovery output appears.

```bash
(
  set -euo pipefail
  cd /home/yash06/DevOps
  systemctl is-active --quiet nginx.service
  systemctl is-active --quiet webapp.service
  sudo -v

  stopped=0
  recover() {
    if (( stopped )); then
      sudo -n systemctl start webapp.service ||
        printf 'Run sudo systemctl start webapp.service now.\n' >&2
    fi
  }
  trap recover EXIT
  trap 'exit 130' INT
  trap 'exit 143' HUP TERM

  started_at=$(date '+%F %T')
  stopped=1
  sudo -n systemctl stop webapp.service

  systemctl show nginx.service webapp.service -p Id -p ActiveState -p SubState -p MainPID
  sudo -n journalctl -u webapp.service --since "$started_at" --no-pager -n 12
  ss -ltn '( sport = :80 or sport = :5000 )'
  listeners=$(ss -H -ltn 'sport = :5000')
  test -z "$listeners"
  echo "No listener on TCP 5000."

  proxy_response=$(curl -sS -i --max-time 5 --resolve devops.localhost:80:127.0.0.1 http://devops.localhost/health)
  printf '%s\n' "$proxy_response"
  grep -q '^HTTP/1.1 502' <<< "$proxy_response"
  direct_exit=0
  curl -fsS --max-time 5 http://127.0.0.1:5000/health || direct_exit=$?
  printf 'Direct Gunicorn curl exit: %s\n' "$direct_exit"
  test "$direct_exit" -eq 7

  monitor_exit=0
  monitor_output=$(./scripts/monitor.sh) || monitor_exit=$?
  printf '%s\nMonitor exit: %s\n' "$monitor_output" "$monitor_exit"
  grep -Fq 'WARN Application health check returned HTTP 502' <<< "$monitor_output"
  test "$monitor_exit" -eq 1
  tail -n 5 /var/log/nginx/devops-error.log

  sudo -n systemctl start webapp.service
  stopped=0
  systemctl show webapp.service -p Id -p ActiveState -p SubState -p MainPID
  curl -fsS --retry 3 --retry-connrefused --max-time 5 \
    --resolve devops.localhost:80:127.0.0.1 -w '\nHTTP %{http_code}\n' http://devops.localhost/ |
    grep -E '<h1>|^HTTP'
  curl -fsS --max-time 5 --resolve devops.localhost:80:127.0.0.1 \
    -w '\nHTTP %{http_code}\n' http://devops.localhost/health
  ss -ltn 'sport = :5000'
  ./scripts/monitor.sh
)
```

If the block cannot restore the service, run `sudo systemctl start webapp.service`, then run `./scripts/setup.sh --check` from the project directory.

## Exercise results

The controlled stop completed at 06:04:57 UTC. `systemctl` showed that Gunicorn had stopped while Nginx stayed active. `journalctl` recorded a successful service stop. `ss` showed no listener on port 5000, and the direct curl request returned connection refused with exit code `7`. The proxied request returned HTTP 502. The monitoring script exited with code `1`.

```text
[2026-12-20T06:04:58+00:00] WARN Application health check returned HTTP 502 (expected 200).
```

The Nginx error log recorded `connect() failed (111: Connection refused) while connecting to upstream` for `http://127.0.0.1:5000/health`. The root cause was the controlled stop of `webapp.service`. With no Gunicorn process accepting connections on port 5000, Nginx could receive requests on port 80 but could not forward them to Flask.

## Recovery

`sudo systemctl start webapp.service` started Gunicorn as PID `7320`. An early request still returned 502 while Gunicorn was starting. The retry let the listener and worker come up. The access log shows the homepage retry and the next health check succeeding in the following logged second.

```text
127.0.0.1 [20/Dec/2026:06:04:58 +0000] "GET / HTTP/1.1" status=502 upstream=127.0.0.1:5000 upstream_status=502
127.0.0.1 [20/Dec/2026:06:04:59 +0000] "GET / HTTP/1.1" status=200 upstream=127.0.0.1:5000 upstream_status=200
127.0.0.1 [20/Dec/2026:06:04:59 +0000] "GET /health HTTP/1.1" status=200 upstream=127.0.0.1:5000 upstream_status=200
[2026-12-20T06:05:00+00:00] OK Application is healthy (HTTP 200).
```

The health body was `{"status":"healthy"}`. The final `./scripts/setup.sh --check` passed, confirming active and enabled Nginx and Gunicorn services and HTTP 200 for both routes. Nginx stayed on PID `284`, and Gunicorn again listened on `127.0.0.1:5000`. Recovery required only starting the stopped service.
