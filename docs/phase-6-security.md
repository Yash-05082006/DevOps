# Phase 6 networking and server security

## Preflight after the WSL restart

Nginx and `webapp.service` were active and enabled. `ssh.socket` was active and enabled, with `ssh.service` inactive while waiting for a connection. The UFW service was enabled and reported `active (exited)`. The live rule status requires `sudo ufw status verbose`.

Port 22 and port 80 listened on IPv4 and IPv6. Gunicorn listened only on `127.0.0.1:5000`. Port 443 had no listener. The SSH configuration includes `/etc/ssh/sshd_config.d/*.conf`, which was empty, and the main file already set `KbdInteractiveAuthentication no`. The user `yash06` had no `~/.ssh` directory.

```text
WSL networking mode: nat
eth0: 172.22.149.157/20
Default IPv4 gateway: 172.22.144.1
GET /health through Nginx: HTTP 200, {"status":"healthy"}
Ping 1.1.1.1: 2 packets transmitted, 2 received, 0% packet loss
dig github.com: status NOERROR, A 4.186.157.192
```

## 1. Inspect firewall rules

Run the commands in Bash from a local WSL terminal. Keep that terminal open throughout. Check for existing firewall rules that could conflict with the requested policy. If there are unexpected rules or UFW IPv6 support is disabled, share the output before changing UFW.

```bash
sudo ufw status verbose
sudo ufw show added
sudo grep -E '^IPV6=' /etc/default/ufw
```

## 2. Set up and verify the SSH key

Run as `yash06` without sudo. The key uses a dedicated filename. If you already have a suitable key, substitute its filename in the key setup and login commands. Enter any key passphrase locally.

```bash
(
  set -eu
  umask 077
  key="$HOME/.ssh/id_ed25519_devops"
  mkdir -p -m 700 "$HOME/.ssh"
  if [ -e "$key" ] || [ -L "$key" ] ||
     [ -e "$key.pub" ] || [ -L "$key.pub" ]; then
    test -f "$key" && test -f "$key.pub" || exit 1
  else
    ssh-keygen -t ed25519 -f "$key" -C "yash06-devops"
  fi
  authorized="$HOME/.ssh/authorized_keys"
  test ! -L "$authorized"
  touch "$authorized"
  chmod 600 "$authorized"
  if ! grep -qxF -- "$(cat "$key.pub")" "$authorized"; then
    printf '\n' >> "$authorized"
    cat "$key.pub" >> "$authorized"
  fi
)
```

On the first connection, compare the server fingerprint shown by SSH to the fingerprint below before accepting it. The SSH command permits only public key authentication. It should print `yash06`.

```bash
ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub
ssh -F /dev/null -o HostKeyAlgorithms=ssh-ed25519 \
  -o IdentitiesOnly=yes -o PreferredAuthentications=publickey \
  -i "$HOME/.ssh/id_ed25519_devops" yash06@127.0.0.1 id -un
```

## 3. Apply SSH hardening

Proceed only after the key login succeeds. The first login activates `ssh.service`, which creates the runtime directory that `sshd -t` needs. Inspect the effective settings, install the project snippet, then validate and confirm the effective values before reloading SSH.

```bash
sudo sshd -t
sudo sshd -T -C user=yash06,host=localhost,addr=127.0.0.1,laddr=127.0.0.1,lport=22 |
  grep -E '^(pubkeyauthentication|passwordauthentication|kbdinteractiveauthentication|authenticationmethods|authorizedkeysfile) '
```

```bash
(
  set -eu
  cd /home/yash06/DevOps
  target=/etc/ssh/sshd_config.d/00-devops-ssh.conf
  sudo test ! -e "$target"
  sudo test ! -L "$target"
  sudo install -o root -g root -m 0644 configs/00-devops-ssh.conf "$target"
  sudo sshd -t
  effective=$(sudo sshd -T -C user=yash06,host=localhost,addr=127.0.0.1,laddr=127.0.0.1,lport=22)
  for setting in 'pubkeyauthentication yes' 'passwordauthentication no' 'kbdinteractiveauthentication no'; do
    printf '%s\n' "$effective" | grep -Fx "$setting"
  done
  if systemctl is-active --quiet ssh.service; then
    sudo systemctl reload ssh.service
  fi
)
```

If validation fails, remove the newly installed snippet with `sudo rm /etc/ssh/sshd_config.d/00-devops-ssh.conf` before retrying. If a login fails after reload, use the local WSL terminal to remove the snippet, run `sudo sshd -t`, then run `sudo systemctl reload ssh.service` if the service is active.

Verify that a new key login succeeds and that password and keyboard-interactive login produce `Permission denied (publickey)`. The second command intentionally fails. It does not send a password.

```bash
ssh -F /dev/null -o HostKeyAlgorithms=ssh-ed25519 \
  -o IdentitiesOnly=yes -o PreferredAuthentications=publickey \
  -i "$HOME/.ssh/id_ed25519_devops" yash06@127.0.0.1 id -un
ssh -F /dev/null -o HostKeyAlgorithms=ssh-ed25519 \
  -o BatchMode=yes -o PubkeyAuthentication=no \
  -o PreferredAuthentications=password,keyboard-interactive yash06@127.0.0.1
```

## 4. Configure UFW

After verifying SSH and reviewing the original rules, add the inbound rules and defaults. The SSH rule comes first.

```bash
sudo ufw allow 22/tcp &&
sudo ufw allow 80/tcp &&
sudo ufw allow 443/tcp &&
sudo ufw default deny incoming &&
sudo ufw default allow outgoing &&
sudo ufw show added
```

Confirm that the output includes the SSH allow rule and that no earlier rule blocks the required access. Then enable UFW and check the live rules. There should be no allow rule for port 5000.

```bash
sudo ufw enable
sudo ufw status verbose
```

## 5. Verify after enabling UFW

```bash
ssh -F /dev/null -o HostKeyAlgorithms=ssh-ed25519 \
  -o IdentitiesOnly=yes -o PreferredAuthentications=publickey \
  -i "$HOME/.ssh/id_ed25519_devops" yash06@127.0.0.1 id -un
curl -fsS --resolve devops.localhost:80:127.0.0.1 -w '\nHTTP %{http_code}\n' http://devops.localhost/ |
  grep -E '<h1>|^HTTP'
curl -fsS --resolve devops.localhost:80:127.0.0.1 -w '\nHTTP %{http_code}\n' http://devops.localhost/health
sudo ss -ltnp '( sport = :22 or sport = :80 or sport = :443 or sport = :5000 )'
ping -c 2 -W 2 1.1.1.1
dig +time=3 +tries=1 github.com A +noall +comments +answer
```

Port 443 is allowed by policy for a future HTTPS service. It has no listener in this phase.

## WSL networking limits

This WSL instance uses NAT. Local SSH and curl confirm that the listeners and applications respond, while `ufw status verbose` confirms the Linux firewall policy. External inbound filtering was not tested. Windows localhost forwarding and Windows or Hyper-V firewall policies can affect access from outside WSL. A test from a separate host is needed to confirm inbound reachability. See [Microsoft's WSL networking guide](https://learn.microsoft.com/en-gb/windows/wsl/networking).

## Security verification results

The manual checks confirmed that key login as `yash06` succeeded before and after SSH hardening. Password and keyboard-interactive authentication were rejected. UFW was active and enabled at startup, with incoming deny and outgoing allow as the default policies. The rules allowed TCP ports 22, 80, and 443 for IPv4 and IPv6.

Both Nginx routes returned HTTP 200. The welcome page showed `DevOps Application Deployment`, and `/health` returned `{"status":"healthy"}`. A listener check confirmed port 22 and port 80 on IPv4 and IPv6, no listener on 443, and Gunicorn bound to `127.0.0.1:5000`. The installed SSH snippet matched the repository copy.

The final ping check reported 0% packet loss, and the DNS query returned `NOERROR`.
