#!/usr/bin/env bash
# Tell an outside service that this laptop and Uptime Kuma are both up.
# If the pings stop, that service sends the alert.
# The ping URL is private, so it lives outside this repo.
set -euo pipefail

url=$(<"${HEARTBEAT_URL_FILE:-$HOME/.config/homelab-heartbeat/url}")
kuma=${KUMA_URL:-http://127.0.0.1:3001/}

# On battery with the lid closed, the laptop is only awake for a moment before it
# sleeps again (see wake-check/), so don't report it as up.
ac=$(<"${AC_FILE:-/sys/class/power_supply/AC/online}")
if [ "$ac" = 0 ] && grep -q closed "${LID_FILE:-/proc/acpi/button/lid/LID/state}"; then
  echo "On battery with the lid closed: not pinging."
  exit 0
fi

curl -fsS -m 10 -o /dev/null "$kuma"
# Keep trying for about 30 seconds, because Wi-Fi is slow to return after sleep.
# The URL goes in on stdin, so it does not show up in the process list.
curl -fsS -m 10 --retry 5 --retry-all-errors -o /dev/null --config - <<< "url = \"$url\""
