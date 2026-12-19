# Phase 5 Nginx reverse proxy

Nginx receives HTTP requests for `devops.localhost` on port 80 and sends them to Gunicorn at `127.0.0.1:5000`. Gunicorn passes the request to Flask and Nginx returns the response to the client. The proxy forwards the request host, client IP address, forwarded address chain, and original scheme.

## Preflight

Nginx 1.24.0 and `webapp.service` were active and enabled. The only enabled site was `default`, with default listeners on IPv4 and IPv6 port 80. The `conf.d` directory was empty and no enabled site used `devops.localhost`. The project site has an explicit hostname so the existing default site can stay enabled.

```text
LISTEN 0      511          0.0.0.0:80        0.0.0.0:*
LISTEN 0      2048       127.0.0.1:5000      0.0.0.0:*
LISTEN 0      511             [::]:80           [::]:*
```

Before installation, a request to `http://127.0.0.1/` returned HTTP 200 with the title `Welcome to nginx!`. The direct Gunicorn health check returned HTTP 200 with `{"status":"healthy"}`.

## Install and reload

Run this block once in WSL. If any command fails, stop and share the output. Nginx reloads only after the full configuration passes `nginx -t`.

```bash
(
  set -eu
  cd /home/yash06/DevOps
  sudo test ! -e /etc/nginx/sites-available/devops
  sudo test ! -L /etc/nginx/sites-available/devops
  sudo test ! -e /etc/nginx/sites-enabled/devops
  sudo test ! -L /etc/nginx/sites-enabled/devops
  sudo install -o root -g root -m 0644 configs/nginx.conf /etc/nginx/sites-available/devops
  sudo ln -s /etc/nginx/sites-available/devops /etc/nginx/sites-enabled/devops
  sudo nginx -t
  sudo systemctl reload nginx
)
```

## Verify the proxy

`--resolve` sends the request to WSL loopback while keeping `devops.localhost` as the request host.

```bash
systemctl status nginx --no-pager --lines=8
systemctl is-enabled nginx
ss -ltn '( sport = :80 or sport = :5000 )'
curl -fsS --resolve devops.localhost:80:127.0.0.1 -w '\nHTTP %{http_code}\n' http://devops.localhost/
curl -fsS --resolve devops.localhost:80:127.0.0.1 -w '\nHTTP %{http_code}\n' http://devops.localhost/health
curl -fsS -w '\nHTTP %{http_code}\n' http://127.0.0.1/ | rg '<title>|^HTTP'
sudo tail -n 10 /var/log/nginx/devops-access.log
sudo wc -l /var/log/nginx/devops-error.log
sudo tail -n 10 /var/log/nginx/devops-error.log
```

Both project routes should return HTTP 200. The health response should be `{"status":"healthy"}`. In the access log, `upstream=127.0.0.1:5000` and `upstream_status=200` confirm that Gunicorn handled the request. The direct request to `127.0.0.1` should still return the default Nginx welcome page.

For a manual browser check, open [the welcome page](http://devops.localhost/) and [the health endpoint](http://devops.localhost/health). The browser check from Windows depends on WSL localhost forwarding. Run the curl checks inside WSL to verify the proxy directly.

## Installation results

After the Nginx setup, IPv4 and IPv6 requests returned HTTP 200. The access log recorded upstream status 200, the project error log contained zero entries, and the Windows browser opened the application at `http://devops.localhost/`. Nginx remained active and enabled. Gunicorn was still bound to `127.0.0.1:5000`, and `/health` returned HTTP 200 with `{"status":"healthy"}` through Nginx.

## Deploy the homepage update

The homepage uses `APP_TITLE` for its title and keeps its existing layout and colors. It now includes a short description, a divider, a green Running badge, and the health endpoint link. The development check returned HTTP 200 for both routes.

Run this block from WSL to install the updated template and change only the title in the deployed environment file. The template remains `root:webapp` with mode `0640`. The environment file remains `root:root` with mode `0600`.

```bash
(
  set -eu
  cd /home/yash06/DevOps
  test "$(sudo grep -c '^APP_TITLE=' /opt/devops/app.env)" -eq 1
  sudo install -o root -g webapp -m 0640 app/templates/index.html /opt/devops/app/templates/index.html
  sudo sed -i 's/^APP_TITLE=.*/APP_TITLE="DevOps Application Deployment"/' /opt/devops/app.env
  sudo stat -c '%a %U:%G %n' /opt/devops/app/templates/index.html /opt/devops/app.env
  sudo systemctl restart webapp.service
)
```

Repeat the two proxy curl checks above after restarting. The welcome page should show `DevOps Application Deployment`.

The deployment permission check returned:

```text
640 root:webapp /opt/devops/app/templates/index.html
600 root:root /opt/devops/app.env
```

After `webapp.service` restarted, both routes returned HTTP 200 over IPv4 and IPv6. The welcome page showed `DevOps Application Deployment`, the description, the divider, the green Running badge, and the View Health Endpoint link. The health response remained `{"status":"healthy"}`.

The Nginx access log recorded these upstream results:

```text
127.0.0.1 [19/Dec/2026:18:42:38 +0000] "GET / HTTP/1.1" status=200 upstream=127.0.0.1:5000 upstream_status=200
127.0.0.1 [19/Dec/2026:18:42:38 +0000] "GET /health HTTP/1.1" status=200 upstream=127.0.0.1:5000 upstream_status=200
::1 [19/Dec/2026:18:42:38 +0000] "GET / HTTP/1.1" status=200 upstream=127.0.0.1:5000 upstream_status=200
::1 [19/Dec/2026:18:42:38 +0000] "GET /health HTTP/1.1" status=200 upstream=127.0.0.1:5000 upstream_status=200
```

The project error log was empty. The default Nginx welcome page still returned HTTP 200, and Gunicorn remained bound to `127.0.0.1:5000`.
