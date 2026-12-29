#!/usr/bin/env bash
# Tell healthchecks.io how the backup went. It sends the alert, also when it hears nothing for too long.
# homelab-backup.service runs this after every backup, even if the backup was killed.
# Run by hand, it reports a failure, so you can test the alert.
# The ping URL is private, so it lives outside this repo.
set -euo pipefail

file="$HOME/.config/homelab-backup/ping-url"
url=$(cat "$file" 2> /dev/null || true)
[[ $url == http*://* ]] || { echo "No alert is set up: there is no address in $file." >&2; exit 0; }

# systemd can also say "success" when a backup was stopped halfway, so the exit code has to be 0 too.
[ "${SERVICE_RESULT:-} ${EXIT_STATUS:-}" = "success 0" ] || url=$url/fail

# Keep trying for a while, because Wi-Fi is slow to return after sleep. systemd allows 90 seconds.
# The URL goes in on stdin, so it does not show up in the process list.
curl -fsS -m 10 --retry 5 --retry-all-errors --retry-max-time 60 -o /dev/null --config - <<< "url = \"$url\""
