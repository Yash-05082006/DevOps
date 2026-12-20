# Phase 7 health monitoring

Run `./scripts/monitor.sh` from the project directory. Each run takes one set of measurements, prints timestamped results, and appends them to `logs/monitor.log`. The script runs without sudo and creates the log directory if needed. Git ignores the logs.

## Measurements and defaults

| Check | Setting | Default | Reason |
| --- | --- | --- | --- |
| CPU | `CPU_THRESHOLD` | 80% | Leaves room for short bursts. The script measures CPU activity over one second using `/proc/stat`. A high sample can be temporary. |
| Memory | `MEMORY_THRESHOLD` | 80% | Leaves room for extra processes. The script uses `MemAvailable` from `/proc/meminfo` so that reclaimable cache is counted as available. |
| Disk | `DISK_THRESHOLD` | 85% | Leaves free space for logs and updates. The script uses `df -P` on the filesystem containing `DISK_PATH`, which defaults to `/`. |
| Application | `HEALTH_URL` | `http://devops.localhost/health` | curl goes through Nginx on port 80 and checks for HTTP 200 with `{"status":"healthy"}`. Connection and total timeouts are 2 and 5 seconds. |

Thresholds accept whole numbers from 0 to 100. The script warns when reported usage is above the threshold. Set `LOG_FILE` to store the log elsewhere.

```bash
./scripts/monitor.sh
CPU_THRESHOLD=75 MEMORY_THRESHOLD=75 DISK_THRESHOLD=80 DISK_PATH=/opt ./scripts/monitor.sh
tail -n 8 logs/monitor.log
```

Exit status `0` means all checks passed. Status `1` means a threshold warning or a failed health check. Status `2` means a configuration, measurement, or logging error. A failed resource measurement is reported, and the other resource and health checks still run.

## Verification results

The normal check reported CPU 0%, memory 10%, disk 1%, and a healthy HTTP 200 response. The test runs appended 25 timestamped lines to a temporary log. Nginx stayed active and the Gunicorn main PID was unchanged.

| Test | Observed result | Exit |
| --- | --- | --- |
| `./scripts/monitor.sh` | All checks reported `OK`. | 0 |
| All thresholds set to `0` | `WARN` for CPU 6%, memory 10%, and disk 1%. A short CPU workload made the CPU warning repeatable. | 1 |
| `HEALTH_URL=http://devops.localhost/phase-7-missing` | `WARN Application health check returned HTTP 404 (expected 200).` | 1 |
| `HEALTH_URL=http://devops.localhost/` | `WARN Application health check returned an unexpected response (HTTP 200).` | 1 |
| `HEALTH_URL=http://127.0.0.1:59999/health` with the port confirmed unused | `WARN Application health check could not reach the endpoint (curl exit 7).` | 1 |
| `DISK_PATH` set to a missing path | `ERROR Could not measure Disk usage.` The health check still reported HTTP 200. | 2 |
| `MEMORY_THRESHOLD=101` | Rejected the invalid threshold. | 2 |
| `LOG_FILE=/proc/self/monitor.log` | Reported that the log file could not be opened. | 2 |

The health failures used alternate URLs, and the checks left the real service running.
