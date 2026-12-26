# TOTM Git

Builds on the official [gitea/gitea](https://hub.docker.com/r/gitea/gitea) image.

- Database: Neon Postgres.
- Render's free disk is temporary. `start.sh` snapshots repositories and uploads
  into the database (checked every 30s, 100 MB limit) and restores them on boot.
- Secrets live in Render environment variables, never in this repository.
- HTTPS only (no SSH). Public sign-up is off.
