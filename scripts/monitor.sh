#!/usr/bin/env bash

set -u -o pipefail
umask 077

project_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd) || exit 2
cpu_threshold=${CPU_THRESHOLD:-80}
memory_threshold=${MEMORY_THRESHOLD:-80}
disk_threshold=${DISK_THRESHOLD:-85}
disk_path=${DISK_PATH:-/}
health_url=${HEALTH_URL:-http://devops.localhost/health}
log_file=${LOG_FILE:-"$project_dir/logs/monitor.log"}
result=0

if ! mkdir -p -- "$(dirname -- "$log_file")" || ! touch -- "$log_file"; then
    printf 'ERROR Cannot open log file: %s\n' "$log_file" >&2
    exit 2
fi

log() {
    local timestamp
    timestamp=$(date -Is) || exit 2
    printf '[%s] %s\n' "$timestamp" "$*" | tee -a -- "$log_file" || exit 2
}

for threshold in "$cpu_threshold" "$memory_threshold" "$disk_threshold"; do
    if [[ ! $threshold =~ ^(0|[1-9][0-9]?|100)$ ]]; then
        log "ERROR CPU_THRESHOLD, MEMORY_THRESHOLD and DISK_THRESHOLD must be integers from 0 to 100."
        exit 2
    fi
done

cpu_sample() {
    awk '$1 == "cpu" && NF >= 9 {
        total = 0
        for (i = 2; i <= 9; i++) total += $i
        printf "%.0f %.0f\n", total, $5 + $6
        found = 1
    }
    END { if (!found) exit 1 }' /proc/stat
}

cpu_usage() {
    local before after first_total first_idle last_total last_idle total_delta idle_delta
    before=$(cpu_sample) || return 1
    sleep 1 || return 1
    after=$(cpu_sample) || return 1
    read -r first_total first_idle <<< "$before"
    read -r last_total last_idle <<< "$after"
    total_delta=$((last_total - first_total))
    idle_delta=$((last_idle - first_idle))
    (( total_delta > 0 && idle_delta >= 0 && idle_delta <= total_delta )) || return 1
    printf '%s\n' "$((100 * (total_delta - idle_delta) / total_delta))"
}

memory_usage() {
    awk '/^MemTotal:/ { total = $2 }
         /^MemAvailable:/ { available = $2; found = 1 }
         END {
             if (!found || total <= 0 || available < 0 || available > total) exit 1
             printf "%d\n", 100 * (total - available) / total
         }' /proc/meminfo
}

disk_usage() {
    df -P -- "$disk_path" | awk 'NR == 2 && $5 ~ /^[0-9]+%$/ {
        sub(/%$/, "", $5)
        print $5
        found = 1
    }
    END { if (!found) exit 1 }'
}

check_usage() {
    local label=$1 threshold=$2 usage
    if ! usage=$("$3") || [[ ! $usage =~ ^[0-9]+$ ]]; then
        log "ERROR Could not measure $label usage."
        result=2
    elif (( usage > threshold )); then
        log "WARN $label usage is ${usage}% (threshold ${threshold}%)."
        if (( result == 0 )); then result=1; fi
    else
        log "OK $label usage is ${usage}% (threshold ${threshold}%)."
    fi
}

check_health() {
    local response curl_status http_status body
    local healthy_json='^[[:space:]]*\{[[:space:]]*"status"[[:space:]]*:[[:space:]]*"healthy"[[:space:]]*\}[[:space:]]*$'
    if response=$(curl --disable --silent --noproxy '*' --connect-timeout 2 --max-time 5 \
        --resolve devops.localhost:80:127.0.0.1 --write-out '\n%{http_code}' -- "$health_url"); then
        http_status=${response##*$'\n'}
        body=${response%$'\n'*}
        if [[ $http_status == 200 && $body =~ $healthy_json ]]; then
            log "OK Application is healthy (HTTP 200)."
            return
        elif [[ $http_status != 200 ]]; then
            log "WARN Application health check returned HTTP $http_status (expected 200)."
        else
            log "WARN Application health check returned an unexpected response (HTTP 200)."
        fi
    else
        curl_status=$?
        if (( curl_status == 127 )); then
            log "ERROR curl is required for the application health check."
            result=2
            return
        fi
        log "WARN Application health check could not reach the endpoint (curl exit $curl_status)."
    fi
    if (( result == 0 )); then result=1; fi
}

check_usage CPU "$cpu_threshold" cpu_usage
check_usage Memory "$memory_threshold" memory_usage
check_usage Disk "$disk_threshold" disk_usage
check_health
exit "$result"
