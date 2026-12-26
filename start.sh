#!/bin/sh
# Render's free tier has no persistent disk, so repositories and uploads are
# snapshotted into Postgres and restored on every boot.
set -eu

export PGHOST="${GITEA__database__HOST%:*}" PGPORT=5432 PGSSLMODE=require
export PGDATABASE="$GITEA__database__NAME" PGUSER="$GITEA__database__USER"
export PGPASSWORD="$GITEA__database__PASSWD"
export GITEA__server__ROOT_URL="${RENDER_EXTERNAL_URL:-http://localhost:3000}/"

sql() { psql -X -q -At -v ON_ERROR_STOP=1 "$@"; }

sql -c "CREATE SCHEMA IF NOT EXISTS backup;
        CREATE TABLE IF NOT EXISTS backup.snapshot(
          id bigserial PRIMARY KEY, made timestamptz DEFAULT now(), data text NOT NULL);"

# Restore. Any failure stops the boot, so an empty disk never replaces a good backup.
mkdir -p /data/git /data/gitea
if [ "$(sql -c 'SELECT count(*) FROM backup.snapshot')" != "0" ]; then
  sql -c 'SELECT data FROM backup.snapshot ORDER BY id DESC LIMIT 1' > /tmp/restore.b64
  base64 -d /tmp/restore.b64 > /tmp/restore.tgz
  tar -xzf /tmp/restore.tgz -C /data
  rm /tmp/restore.b64 /tmp/restore.tgz
  echo "backup: restored latest snapshot"
fi
chown -R git:git /data/git /data/gitea
touch /tmp/last-backup

snapshot() {
  touch /tmp/next-marker
  tar -czf /tmp/snap.tgz -C /data \
    --exclude=gitea/log --exclude=gitea/indexers --exclude=gitea/queues \
    --exclude=gitea/sessions --exclude=gitea/conf --exclude=gitea/tmp git gitea || return 1
  if [ "$(stat -c %s /tmp/snap.tgz)" -gt 100000000 ]; then
    echo "backup: SKIPPED, snapshot is over 100 MB"; return 1
  fi
  base64 /tmp/snap.tgz | tr -d '\n' > /tmp/snap.b64
  echo >> /tmp/snap.b64
  sql -c '\copy backup.snapshot(data) from /tmp/snap.b64' || return 1
  sql -c 'DELETE FROM backup.snapshot WHERE id NOT IN
            (SELECT id FROM backup.snapshot ORDER BY id DESC LIMIT 2)' || return 1
  mv /tmp/next-marker /tmp/last-backup
  rm /tmp/snap.tgz /tmp/snap.b64
  echo "backup: saved"
}

backup_loop() {
  while sleep 30; do
    changed=$(find /data/git /data/gitea \
      \( -path /data/gitea/log -o -path /data/gitea/indexers -o -path /data/gitea/queues \
         -o -path /data/gitea/sessions -o -path /data/gitea/conf -o -path /data/gitea/tmp \) -prune \
      -o -newer /tmp/last-backup -print | head -n 1)
    if [ -n "$changed" ]; then snapshot || echo "backup: FAILED, will retry"; fi
  done
}

create_admin() {
  until curl -fsS http://127.0.0.1:3000/api/healthz >/dev/null 2>&1; do sleep 5; done
  [ -n "${ADMIN_PASSWORD:-}" ] || return 0
  su-exec git gitea --config /data/gitea/conf/app.ini admin user create --admin \
    --username "$ADMIN_USER" --password "$ADMIN_PASSWORD" --email "$ADMIN_EMAIL" \
    --must-change-password=true >/dev/null 2>&1 \
    && echo "admin: created $ADMIN_USER" || echo "admin: not created (probably already exists)"
}

backup_loop &
create_admin &
exec /usr/bin/entrypoint "$@"
