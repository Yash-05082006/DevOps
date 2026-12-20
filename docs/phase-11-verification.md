# Final verification and submission checklist

The assignment is worth 40 marks. The checklist follows the nine requirements supplied for the assignment. No individual mark allocations were supplied.

| Requirement | Status and evidence |
| --- | --- |
| 1. Project structure, dedicated service account, and permissions | Verified. `webapp` has no interactive shell. Deployed folders and files are separated from the checkout under `/opt/devops`. The permission check as `webapp` found no writable application or dependency files. See [server preparation](phase-03-server-preparation.md) and [deployment](phase-04-deployment.md). |
| 2. Managed background process, reverse proxy, settings, and environment | Verified. systemd manages Gunicorn on `127.0.0.1:5000`. Nginx listens on 80 and forwards to Gunicorn. `APP_TITLE` comes from the protected environment file. Both routes returned HTTP 200. See [deployment](phase-04-deployment.md) and [Nginx](phase-05-nginx.md). |
| 3. SSH key login and firewall | Verified on WSL during Phase 6 and repeated during Phase 8. Key login succeeded and password and keyboard-interactive methods were rejected. UFW allows TCP 22, 80, and 443 for IPv4 and IPv6. The HTTPS port is reserved and has no listener. See [security verification](phase-06-security.md). |
| 4. Network verification | Verified with curl, ss, ping, and dig. The final WSL checks returned HTTP 200, loopback-only port 5000, 0% ping packet loss, and DNS status `NOERROR`. External inbound filtering on WSL NAT was not tested. |
| 5. Controlled failure and recovery | Verified. Stopping Gunicorn caused Nginx 502, direct curl exit 7, and a monitoring warning. Restarting restored both routes. The [failure record](phase-09-troubleshooting.md) includes the startup delay and actual logs. |
| 6. Timestamped resource and health monitoring | Verified. [monitor.sh](../scripts/monitor.sh) checks CPU, memory, disk, and the proxied health route. The [monitoring evidence](phase-07-monitoring.md) includes normal checks, threshold warnings, failed HTTP checks, and log and command failures. |
| 7. Repeatable setup on a fresh Ubuntu VM | Verified on WSL and in two separate Ubuntu 24.04.5 QEMU guests. The original release and refined installer passed fresh setup, repeat execution, public key authentication, UFW, and outside-guest HTTP checks. |
| 8. GitHub history, branches, PRs, conflict, and release | Verified. The `v1.0` history contains 15 commits, including the original nine meaningful project commits. Both feature branches remain on GitHub, [PR #1](https://github.com/Yash-05082006/DevOps/pull/1) and [PR #2](https://github.com/Yash-05082006/DevOps/pull/2) are merged, and the conflict resolution is commit `2328570`. The [workflow guide](phase-10-git-workflow.md) records the annotated tag and conflict output. |
| 9. README, scripts, configuration, docs, and 4 to 6 page report | Verified. The project includes the [README](../README.md), phase evidence, and the black and white Word report kept locally as `devops-end-term-report.docx`. All six pages were rendered and inspected. |

## Source and documentation review

The audit covered the tracked Flask source and template, both Bash scripts, all deployment configuration files, dependency pins, ignore rules, and the phase documents. Flask and Gunicorn are the only direct Python requirements. The README consolidates the run, deployment, and troubleshooting instructions and uses a separate development port. The first VM installation showed that APT recommended a compiler toolchain through the Python pip package. The refined installer passes `--no-install-recommends` to install the requested packages and their required dependencies. The local virtual environment, caches, environment file, and monitor logs remain ignored.

## Final WSL observations

The tracked SSH, systemd, and Nginx configuration was compared with the installed copies. The WSL service account and top deployment directory returned:

```text
webapp:x:999:989::/nonexistent:/usr/sbin/nologin
uid=999(webapp) gid=989(webapp) groups=989(webapp)
750 root:webapp /opt/devops
```

The setup check and network commands returned:

```text
Nginx and webapp are active and enabled. SSH is available.
Nginx: homepage HTTP 200, health HTTP 200 {"status":"healthy"}
ping: 2 packets transmitted, 2 received, 0% packet loss
dig github.com: NOERROR, A 4.186.157.192
```

The initial Phase 11 WSL monitoring sample reported CPU 0%, memory 11%, disk 1%, and HTTP 200 on the health route. The post-refinement sample also reported healthy. Nginx, webapp, the SSH socket, and UFW were active and enabled. The final password and keyboard-interactive attempt returned `Permission denied (publickey)` with exit code 255. The unattended WSL key attempt did not authenticate. The verified WSL key login evidence comes from the manual Phase 6 and Phase 8 checks.

## Fresh Ubuntu VM and report checks

The clean test guests used QEMU 8.2.2 and the official [Ubuntu 24.04 minimal cloud image](https://cloud-images.ubuntu.com/minimal/releases/noble/release/). The image matched the published SHA-256 checksum `998917f30f02a11770923b651ee0b8526b54096b375981b4b3d1fbf232e59b60`. Each guest had its own writable disk and disposable SSH access. Git was installed for checkout, then the `v1.0` bundle was transferred without GitHub credentials. The refined guest used the same release files with the final installer change applied.

```text
Ubuntu 24.04.5 LTS
qemu
6.8.0-155-generic
Clean baseline confirmed: no webapp or /opt/devops.
Nginx, venv, dnsutils and gh were absent before setup.
```

The original installer selected 132 new APT packages, including the recommended toolchain. The refined installer selected 27 new packages. Those counts exclude the separate Git bootstrap step.

The original `v1.0` deployment passed `nginx -t`, both HTTP probes, and the permission check. It reported the locked account and:

```text
webapp L
750 root:webapp /opt/devops
750 root:webapp /opt/devops/.venv
640 root:webapp /opt/devops/app/app.py
600 root:root /opt/devops/app.env
Writable paths: <>
No broken requirements found.
```

The `v1.0` guest also passed both security runs and a repeat deployment without changing Nginx PID `3393` or Gunicorn PID `4046`. A new SSH connection accepted public-key login and rejected a password-only client. From outside the guest, both routes returned HTTP 200 through the test forward to port 80. The separate forward to port 5000 returned no HTTP response.

The refined guest ran the reviewed setup script with SHA-256 `751352b7902642da99308eb6ca305f210e8e6736cc16e1890616c715d5c4c1e4`. Neither `gcc` nor `build-essential` was installed. The repeat deployment preserved the environment, Nginx PID `2192`, and Gunicorn PID `2704`. Both security runs verified a public key session. UFW stayed active with exactly the project allow rules for TCP 22, 80, and 443, for both IPv4 and IPv6. There were no duplicate rules.

```text
Writable paths: <>
No broken requirements found.
New public-key SSH session: devopscheck
devopscheck@127.0.0.1: Permission denied (publickey).
Outside guest: GET / HTTP 200
Outside guest: GET /health HTTP 200
{"status":"healthy"}
No HTTP response from guest port 5000 through the external test forwarding path.
```

The Word report rendered as six pages in Microsoft Word. Visual inspection covered all six pages. The rendered pages have Calibri 12 body text, larger bold headings, monochrome text and rules, and a visible page border on all four sides. The project identity appears at the top of page one. No mandatory assignment requirement remains pending.
