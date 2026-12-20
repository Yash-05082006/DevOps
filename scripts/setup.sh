#!/usr/bin/env bash

set -Eeuo pipefail
export LC_ALL=C
umask 022

trap 'printf "Setup stopped at line %s (exit %s). Review the error before retrying.\n" "$LINENO" "$?" >&2' ERR

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
deploy=/opt/devops
unit=/etc/systemd/system/webapp.service
site=/etc/nginx/sites-available/devops
enabled_site=/etc/nginx/sites-enabled/devops
ssh_config=/etc/ssh/sshd_config.d/00-devops-ssh.conf
packages=(python3 python3-pip python3-venv nginx openssh-server ufw dnsutils git gh curl iproute2 iputils-ping)

fail() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
note() { printf '%s\n' "$*"; }
exists() { [[ -e $1 || -L $1 ]]; }

usage() {
    cat <<'EOF'
Usage: scripts/setup.sh --check
       sudo scripts/setup.sh --deploy
       sudo scripts/setup.sh --secure "$SSH_CONNECTION"

--check checks the running deployment without making changes.
--deploy installs packages and deploys the application and Nginx.
--secure applies SSH and UFW settings from a verified public-key SSH session.
EOF
}

check_platform() {
    . /etc/os-release
    [[ $ID == ubuntu && $VERSION_ID == 24.04 ]] || fail "Ubuntu 24.04 is required."
    [[ $(ps -p 1 -o comm=) == systemd ]] || fail "systemd must be PID 1."
}

missing_packages() {
    local package state
    for package in "${packages[@]}"; do
        state=$(dpkg-query -W -f='${db:Status-Status}' "$package" 2>/dev/null) || true
        if [[ $state != installed ]]; then printf '%s\n' "$package"; fi
    done
}

ensure_packages() {
    local missing=()
    mapfile -t missing < <(missing_packages)
    if (( ${#missing[@]} > 0 )); then
        apt-get update
        apt-get install -y --no-install-recommends -- "${missing[@]}"
    else
        note "Required packages are already installed."
    fi
}

check_account() {
    local uid gid home shell
    id webapp >/dev/null 2>&1 || fail "The webapp account is absent."
    IFS=: read -r _ _ uid gid _ home shell <<< "$(getent passwd webapp)"
    [[ $uid -gt 0 && $uid -lt 1000 && $home == /nonexistent && $shell == /usr/sbin/nologin ]] ||
        fail "Existing webapp account does not match the project service account."
    [[ $(id -gn webapp) == webapp && $(id -G webapp) == "$gid" ]] ||
        fail "Existing webapp account has unexpected group membership."
}

check_read_only() {
    local writable
    writable=$(cd /tmp && runuser -u webapp -- find "$deploy/app" "$deploy/.venv" -writable -print -quit)
    [[ -z $writable ]] || fail "webapp can write to the deployment: $writable"
}

ensure_directory() {
    local path=$1
    [[ ! -L $path && ( ! -e $path || -d $path ) ]] || fail "Unexpected deployment path: $path"
    if [[ -d $path && $(stat -c '%u' "$path") != 0 ]]; then fail "Directory is not root owned: $path"; fi
    if [[ ! -d $path || $(stat -c '%a %U:%G' "$path") != '750 root:webapp' ]]; then
        install -d -o root -g webapp -m 0750 -- "$path"
    fi
}

config_available() {
    local source=$1 target=$2
    if exists "$target"; then
        [[ -f $target && ! -L $target && $(stat -c '%a %U:%G' "$target") == '644 root:root' ]] &&
            cmp -s -- "$source" "$target" || fail "Review existing configuration: $target"
    fi
}

dependencies_match() {
    "$deploy/.venv/bin/python" - "$deploy/app/requirements.txt" <<'PY'
from importlib.metadata import PackageNotFoundError, version
from pathlib import Path
import sys

for line in Path(sys.argv[1]).read_text().splitlines():
    name, expected = line.split("==", 1)
    try:
        if version(name) != expected:
            sys.exit(1)
    except PackageNotFoundError:
        sys.exit(1)
PY
}

enable_service() {
    local service=$1
    if ! systemctl is-enabled --quiet "$service"; then systemctl enable "$service"; fi
    if ! systemctl is-active --quiet "$service"; then systemctl start "$service"; fi
}

check_services() {
    local body listeners service home_status
    for service in webapp.service nginx.service; do
        systemctl is-active --quiet "$service" || fail "$service is not active."
        systemctl is-enabled --quiet "$service" || fail "$service is not enabled."
    done
    if ! systemctl is-active --quiet ssh.socket && ! systemctl is-active --quiet ssh.service; then
        fail "Neither SSH listener unit is active."
    fi
    listeners=$(ss -H -ltn 'sport = :5000' | awk '{print $4}')
    [[ $listeners == 127.0.0.1:5000 ]] || fail "Expected only a loopback listener on TCP 5000."
    home_status=$(curl --disable --noproxy '*' -fsS --max-time 5 --retry 2 --retry-connrefused \
        --resolve devops.localhost:80:127.0.0.1 -o /dev/null -w '%{http_code}' http://devops.localhost/)
    [[ $home_status == 200 ]] || fail "Nginx did not return HTTP 200 for the homepage."
    body=$(curl --disable --noproxy '*' -fsS --max-time 5 \
        --resolve devops.localhost:80:127.0.0.1 -w '\n%{http_code}' http://devops.localhost/health)
    [[ $body == $'{"status":"healthy"}\n\n200' || $body == $'{"status":"healthy"}\n200' ]] ||
        fail "Nginx did not return HTTP 200 with the expected health JSON."
    note "Nginx and webapp are active and enabled. SSH is available."
    note 'Nginx: homepage HTTP 200, health HTTP 200 {"status":"healthy"}'
}

apply_deployment() {
    local file target changed=0 new_site=0 new_link=0
    config_available "$repo/configs/webapp.service" "$unit"
    config_available "$repo/configs/nginx.conf" "$site"
    if exists "$enabled_site"; then
        [[ -L $enabled_site && $(readlink "$enabled_site") == "$site" ]] || fail "Review $enabled_site."
    fi
    ensure_packages
    if ! getent passwd webapp >/dev/null; then
        ! getent group webapp >/dev/null || fail "The webapp group already exists without its account."
        useradd --system --user-group --no-create-home --home-dir /nonexistent --shell /usr/sbin/nologin webapp
    fi
    check_account
    [[ $(passwd -S webapp | awk '{print $2}') == L ]] || fail "The webapp account password is not locked."
    for target in "$deploy" "$deploy/app" "$deploy/app/templates" "$deploy/.venv"; do
        ensure_directory "$target"
    done
    check_read_only
    for file in app.py requirements.txt templates/index.html; do
        target="$deploy/app/$file"
        [[ ! -L $target && ( ! -e $target || -f $target ) ]] || fail "Unexpected deployed file: $target"
        if ! cmp -s -- "$repo/app/$file" "$target" || [[ $(stat -c '%a %U:%G' "$target") != '640 root:webapp' ]]; then
            install -o root -g webapp -m 0640 -- "$repo/app/$file" "$target"
            changed=1
        fi
    done
    if [[ ! -x $deploy/.venv/bin/python ]]; then
        python3 -m venv "$deploy/.venv"
        changed=1
    fi
    [[ -f $deploy/.venv/pyvenv.cfg && -z $(find "$deploy/.venv" ! -user root -print -quit) ]] ||
        fail "The deployment virtual environment is not root owned or is incomplete."
    check_read_only
    if ! dependencies_match || ! "$deploy/.venv/bin/python" -m pip check >/dev/null; then
        "$deploy/.venv/bin/python" -m pip --no-cache-dir install -r "$deploy/app/requirements.txt"
        "$deploy/.venv/bin/python" -m pip check
        changed=1
    fi
    if exists "$deploy/app.env"; then
        [[ -f $deploy/app.env && ! -L $deploy/app.env && $(stat -c '%a %U:%G' "$deploy/app.env") == '600 root:root' ]] ||
            fail "Review existing environment file permissions at $deploy/app.env."
        note "Preserved existing application environment."
    else
        install -o root -g root -m 0600 -- "$repo/configs/app.env.example" "$deploy/app.env"
        changed=1
    fi
    systemd-analyze verify "$repo/configs/webapp.service"
    if ! exists "$unit"; then
        install -o root -g root -m 0644 -- "$repo/configs/webapp.service" "$unit"
        systemctl daemon-reload
        changed=1
    elif [[ $(systemctl show -p NeedDaemonReload --value webapp.service) == yes ]]; then
        systemctl daemon-reload
    fi
    if (( changed )) && systemctl is-active --quiet webapp.service; then systemctl restart webapp.service; fi
    enable_service webapp.service
    if ! exists "$site"; then
        install -o root -g root -m 0644 -- "$repo/configs/nginx.conf" "$site"
        new_site=1
    fi
    if ! exists "$enabled_site"; then
        ln -s -- "$site" "$enabled_site"
        new_link=1
    fi
    if ! nginx -t || { (( new_link || new_site )) && systemctl is-active --quiet nginx.service && ! systemctl reload nginx.service; }; then
        if (( new_link )); then rm -- "$enabled_site"; fi
        if (( new_site )); then rm -- "$site"; fi
        fail "Nginx configuration did not pass validation or reload."
    fi
    enable_service nginx.service
    if ! systemctl is-active --quiet ssh.socket && ! systemctl is-active --quiet ssh.service; then
        enable_service ssh.socket
    fi
    check_services
}

verify_key_session() {
    local peer peer_port local_ip local_port extra admin=${SUDO_USER:-}
    read -r peer peer_port local_ip local_port extra <<< "$1"
    [[ -n $admin && $admin != root && $peer =~ ^[0-9a-fA-F:.]+$ && $peer_port =~ ^[0-9]+$ &&
        $local_ip =~ ^[0-9a-fA-F:.]+$ && $local_port == 22 && -z $extra ]] ||
        fail 'Run --secure with "$SSH_CONNECTION" from a public-key SSH session on port 22.'
    [[ -n $(ss -Htn state established "( src $local_ip and dst $peer and sport = :22 and dport = :$peer_port )") ]] ||
        fail "The supplied SSH connection is not established."
    journalctl -b -u ssh.service --since '1 hour ago' -o cat --no-pager |
        grep -F "Accepted publickey for $admin from $peer port $peer_port ssh2:" >/dev/null ||
        fail "No matching recent public-key login is recorded by sshd."
    note "Verified public-key login for $admin."
}

apply_security() {
    local peer peer_port local_ip local_port effective rules rule status port added=0
    verify_key_session "$1"
    read -r peer peer_port local_ip local_port <<< "$1"
    config_available "$repo/configs/00-devops-ssh.conf" "$ssh_config"
    grep -qx 'IPV6=yes' /etc/default/ufw || fail "Review IPv6 policy in /etc/default/ufw."
    rules=$(ufw show added)
    while IFS= read -r rule; do
        case $rule in
            'ufw allow 22/tcp'|'ufw allow 80/tcp'|'ufw allow 443/tcp') ;;
            ufw\ *) fail "Review existing UFW rules before applying the project policy." ;;
        esac
    done <<< "$rules"
    if ! exists "$ssh_config"; then
        install -o root -g root -m 0644 -- "$repo/configs/00-devops-ssh.conf" "$ssh_config"
        added=1
    fi
    if ! sshd -t ||
        ! effective=$(sshd -T -C "user=$SUDO_USER,host=$peer,addr=$peer,laddr=$local_ip,lport=$local_port") ||
        ! grep -qx 'pubkeyauthentication yes' <<< "$effective" ||
        ! grep -qx 'passwordauthentication no' <<< "$effective" ||
        ! grep -qx 'kbdinteractiveauthentication no' <<< "$effective" ||
        { (( added )) && ! systemctl reload ssh.service; }; then
        if (( added )); then rm -- "$ssh_config"; fi
        fail "SSH hardening did not pass validation or reload."
    fi
    for port in 22 80 443; do
        if ! grep -qx "ufw allow $port/tcp" <<< "$rules"; then ufw allow "$port/tcp"; fi
    done
    grep -qx 'DEFAULT_INPUT_POLICY="DROP"' /etc/default/ufw || ufw default deny incoming
    grep -qx 'DEFAULT_OUTPUT_POLICY="ACCEPT"' /etc/default/ufw || ufw default allow outgoing
    status=$(ufw status verbose)
    if ! grep -qx 'Status: active' <<< "$status"; then ufw --force enable; fi
    if ! systemctl is-enabled --quiet ufw.service; then systemctl enable ufw.service; fi
    status=$(ufw status verbose)
    grep -qx 'Status: active' <<< "$status" || fail "UFW did not become active."
    grep -Fq 'Default: deny (incoming), allow (outgoing)' <<< "$status" || fail "Unexpected UFW defaults."
    for port in 22 80 443; do
        grep -Eq "^$port/tcp[[:space:]]+ALLOW IN[[:space:]]+Anywhere" <<< "$status" &&
            grep -Eq "^$port/tcp \(v6\)[[:space:]]+ALLOW IN[[:space:]]+Anywhere" <<< "$status" ||
            fail "Missing IPv4 or IPv6 UFW allow rule for TCP $port."
    done
    printf '%s\n' "$status"
    check_services
}

case ${1:-} in
    --help|-h|'') usage ;;
    --check)
        [[ $# == 1 ]] || fail "Usage: scripts/setup.sh --check"
        check_platform
        missing=$(missing_packages)
        [[ -z $missing ]] || fail "Missing packages: $missing"
        check_account
        check_services
        ;;
    --deploy)
        [[ $# == 1 && $EUID == 0 ]] || fail "Usage: sudo scripts/setup.sh --deploy"
        check_platform
        apply_deployment
        ;;
    --secure)
        [[ $# == 2 && $EUID == 0 ]] || fail 'Usage: sudo scripts/setup.sh --secure "$SSH_CONNECTION"'
        check_platform
        apply_security "$2"
        ;;
    *) usage >&2; exit 2 ;;
esac
