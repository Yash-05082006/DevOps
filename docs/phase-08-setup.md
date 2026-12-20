# Phase 8 automated setup

`scripts/setup.sh` supports Ubuntu 24.04 with systemd. It has three modes.

| Mode | What it does |
| --- | --- |
| `--deploy` | Installs missing packages, creates the locked `webapp` account, and deploys the application, virtual environment, systemd unit, and Nginx site. |
| `--secure "$SSH_CONNECTION"` | Requires a live SSH connection and a matching public key login in the SSH journal. It validates the SSH settings before reload, then applies the UFW policy. |
| `--check` | Checks packages, the account, service state, the Gunicorn listener, and both routes through Nginx. Runs without sudo. |

The deployment uses a separate, root-managed virtual environment under `/opt/devops`. The service account cannot write to its code or dependencies. On repeat runs, matching files, packages, and dependencies are reused. The existing private application environment is preserved, and SSH keys and authorized keys are never written by the script. If a project system configuration differs, or UFW already has other rules, review the difference before making changes.

## Reproduce on a fresh VM

1. Start a fresh Ubuntu 24.04 VM with a local console, internet access, and a non-root administrator with sudo. Install Git for the initial checkout if needed. Use the authenticated repository or transfer a Git bundle of the release when the VM has no GitHub credentials.

   ```bash
   sudo apt-get update
   sudo apt-get install -y --no-install-recommends git
   git clone https://github.com/Yash-05082006/DevOps.git
   cd DevOps
   git rev-parse HEAD
   sudo ./scripts/setup.sh --deploy
   ./scripts/setup.sh --check
   ```

   To verify the current submission without copying GitHub credentials, create a bundle in the existing checkout with `git bundle create /tmp/devops.bundle refs/heads/main refs/tags/v1.0`. Transfer it to the guest home directory with `scp` using the VM administrator's public key login. Replace the GitHub clone command with `git clone --branch main ~/devops.bundle DevOps`. To verify the earlier release instead, check out `v1.0` in the guest before running setup.

2. Add your workstation's **public** SSH key to the VM administrator account using the provisioning method or the VM console. Keep the private key on the workstation. Open a second session from the workstation using public key authentication. Replace `ADMIN` and `VM_IP` with your administrator name and VM address. Verify the VM host key on the console before trusting it from the workstation.

   ```bash
   ssh -o PreferredAuthentications=publickey -o PasswordAuthentication=no \
     -o KbdInteractiveAuthentication=no ADMIN@VM_IP
   ```

3. In that SSH session, run the security stage. Keep the VM console and this session open while testing a new key login. The script adds the port 22 rule before enabling UFW. Port 443 is permitted for future HTTPS, with no HTTPS service configured.

   ```bash
   cd ~/DevOps
   sudo ./scripts/setup.sh --secure "$SSH_CONNECTION"
   ./scripts/setup.sh --check
   ```

4. Open a fresh SSH connection from the workstation to verify key login. Use the rejection test in the [Phase 6 guide](phase-06-security.md) with the VM username, address, and client key. From the workstation, verify port 80 and Nginx routing using the VM IP in `--resolve`.

   ```bash
   curl --resolve devops.localhost:80:VM_IP -fsS http://devops.localhost/
   curl --resolve devops.localhost:80:VM_IP -fsS http://devops.localhost/health
   ```

5. Run `--deploy` again and compare the service PIDs before and after. Run `--secure` from a verified SSH session again to check that the firewall rules have no duplicates. Save the results and note the VM image and Ubuntu version.

## Fresh VM evidence checklist

Check out the release tag you intend to verify before running setup. Record the exact revision with `git rev-parse HEAD` and keep the following evidence from that VM:

- VM image, Ubuntu version, and setup commands with their exit results.
- A successful `./scripts/setup.sh --check`, plus the two HTTP responses from a separate client.
- SSH key login and password rejection, active UFW rules, and the repeat deployment results.
- Any setup failure and its resolution. Keep credentials and key material out of the evidence.

Record WSL and fresh VM results separately. The WSL run does not verify package installation or inbound access on a clean VM.

## WSL verification

`bash -n scripts/setup.sh` passed. The apply modes rejected calls without root. Two read-only runs returned:

```text
Nginx and webapp are active and enabled. SSH is available.
Nginx: homepage HTTP 200, health HTTP 200 {"status":"healthy"}
```

Nginx PID `284` and Gunicorn PID `209` stayed the same across both checks.

For the privileged re-execution test on this existing WSL deployment, run from the local WSL terminal:

```bash
(
  set -eu
  cd /home/yash06/DevOps
  before=$(systemctl show nginx.service webapp.service -p Id -p MainPID)
  sudo ./scripts/setup.sh --deploy
  sudo ./scripts/setup.sh --deploy
  after=$(systemctl show nginx.service webapp.service -p Id -p MainPID)
  printf 'Before:\n%s\nAfter:\n%s\n' "$before" "$after"
  test "$before" = "$after"
)
```

Then run the WSL key login below. In the new SSH session, run `--secure` twice and check the live UFW policy.

```bash
ssh -F /dev/null -o IdentitiesOnly=yes -o PreferredAuthentications=publickey \
  -i "$HOME/.ssh/id_ed25519_devops" yash06@127.0.0.1
```

```bash
cd /home/yash06/DevOps &&
sudo ./scripts/setup.sh --secure "$SSH_CONNECTION" &&
sudo ./scripts/setup.sh --secure "$SSH_CONNECTION" &&
sudo ufw status verbose
```

### Privileged WSL results

Both `--deploy` executions succeeded. Nginx stayed on PID `284` and Gunicorn stayed on PID `209`. The existing application environment was preserved.

Both `--secure` executions verified a public key login before applying settings. The final UFW check showed no duplicate rules. The final setup check confirmed active services and HTTP 200 from both routes through Nginx.

These Phase 8 results cover repeat execution on the existing WSL deployment. See [final verification](phase-11-verification.md) for the separate Ubuntu VM evidence.
