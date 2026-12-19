# DevOps 1 End-Term Project

This project is for DevOps 1 (STDE202). Its objective is to deploy a simple web application on Ubuntu 24.04 and document how to install, run, secure, monitor, and troubleshoot it.

## Planned setup

- Build a Flask application with a `/health` endpoint and serve it with Gunicorn.
- Run the application as a dedicated user under systemd and use Nginx as a reverse proxy.
- Use OpenSSH with key authentication and UFW to manage incoming access.
- Write Bash scripts to set up the server and monitor resource usage and application health.
- Develop in WSL 2 and verify the setup script on a fresh Ubuntu 24.04 VM.
- Track project changes, reviews, and releases with Git and GitHub.

## Project structure

| Path | Purpose |
| --- | --- |
| `app/` | Flask application code |
| `scripts/` | Server setup and monitoring scripts |
| `configs/` | Service and reverse proxy configuration |
| `docs/` | Verification notes, troubleshooting, and the final report |

Phase 1 adds the project structure and this README. The application and deployment work are planned for later phases.
