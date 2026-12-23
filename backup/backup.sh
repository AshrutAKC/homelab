#!/usr/bin/env bash
# Back up the homelab into an encrypted restic repository.
# Runs daily from homelab-backup.timer. Run it now:
#   systemctl --user start homelab-backup.service
#
# See or restore backups:
#   export RESTIC_REPOSITORY=~/backups/homelab
#   export RESTIC_PASSWORD_FILE=~/.config/homelab-backup/password
#   restic snapshots
#   restic restore latest --target ~/restored
# The database copies are under .cache/homelab-backup/ in the restored folder.
set -euo pipefail
umask 077

export RESTIC_REPOSITORY="$HOME/backups/homelab"
export RESTIC_PASSWORD_FILE="$HOME/.config/homelab-backup/password"
stage="$HOME/.cache/homelab-backup"
kuma_data="$HOME/homelab/uptime-kuma/data"
status=0

rm -rf "$stage"
mkdir -p "$stage"
trap 'rm -rf "$stage"' EXIT

# Copying a live SQLite file can give a broken copy, so ask SQLite for a clean one.
copy_db() { # container, name, command that writes /tmp/backup.db in the container
  local container=$1 name=$2
  shift 2
  if docker exec "$container" "$@" &&
    docker cp -q "$container:/tmp/backup.db" "$stage/$name" &&
    [ "$(python3 -I -c 'import sqlite3, sys
print(sqlite3.connect(sys.argv[1]).execute("PRAGMA integrity_check").fetchone()[0])' "$stage/$name")" = ok ]; then
    echo "Copied $name"
  else
    echo "ERROR: could not copy $name from $container" >&2
    rm -f "$stage/$name"
    status=1
  fi
  docker exec "$container" rm -f /tmp/backup.db || true
}

copy_db uptime-kuma kuma.db \
  sqlite3 -cmd ".timeout 10000" /app/data/kuma.db ".backup /tmp/backup.db"
copy_db homelab-helper homelab-helper.db \
  python3 -c 'import sqlite3
dst = sqlite3.connect("/tmp/backup.db")
sqlite3.connect("/data/homelab.db").backup(dst)
dst.close()'

# One failed app does not stop the rest from being saved, but the run still ends as failed.
restic backup --exclude "$kuma_data/kuma.db*" \
  "$stage" \
  "$HOME/homelab" \
  "$HOME/Desktop/homelab-helper" \
  /etc/udev/rules.d/99-no-touch-wake.rules \
  /etc/systemd/logind.conf.d/lid.conf

# Never drop old backups after a run that missed something.
if [ "$status" -eq 0 ]; then
  restic forget --group-by host --keep-daily 7 --keep-weekly 4 --keep-monthly 6 --prune
  restic check
fi
exit "$status"
