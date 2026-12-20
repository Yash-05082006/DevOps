# Phase 2 local verification

Gunicorn ran from the existing `.venv` on `127.0.0.1:5000`. These are excerpts from the curl and ss checks.

```text
GET / HTTP 200
    <h1>DevOps 1 End-Term Project</h1>
    <p>Application status: <strong>Running</strong></p>
GET /health HTTP 200 application/json
{"status":"healthy"}
State  Recv-Q Send-Q Local Address:Port Peer Address:PortProcess
LISTEN 0      2048       127.0.0.1:5000      0.0.0.0:*
```

After loading `configs/app.env.example`, Gunicorn was started again and curl returned the configured title.

```text
GET / HTTP 200
    <h1>DevOps 1 Local Demo</h1>
    <p>Application status: <strong>Running</strong></p>
```

The temporary Gunicorn process was stopped. A final `ss -H -ltn 'sport = :5000'` returned no rows.
