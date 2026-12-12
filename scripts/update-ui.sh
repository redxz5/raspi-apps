#!/usr/bin/env bash
# Tiny web page with an "Update now" button, linked from the Homepage dashboard.
#
#   GET  /         status of the last image refresh + its log
#   POST /update   start raspi-deploy-refresh.service (re-pull images, redeploy all apps)
#
# Runs once per HTTP connection via raspi-update-ui.socket (stdin/stdout = the socket),
# as root so it can start the refresh unit. It never runs anything from the request.
set -uo pipefail

UNIT="raspi-deploy-refresh.service"

respond() { # status, content-type, body, [extra header]
  printf 'HTTP/1.1 %s\r\nContent-Type: %s\r\nCache-Control: no-store\r\nConnection: close\r\n%s\r\n%s' \
    "$1" "$2" "${4:+$4$'\r\n'}" "$3"
}

html_escape() { sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'; }

# --- Parse the request line and the headers we care about.
read -r -t 5 method path _ || exit 0
path="${path%$'\r'}"
host="" origin=""
while IFS= read -r -t 5 line; do
  line="${line%$'\r'}"
  [[ -z "$line" ]] && break
  case "${line,,}" in
    host:*)   host="${line#*:}";   host="${host# }" ;;
    origin:*) origin="${line#*:}"; origin="${origin# }" ;;
  esac
done

if [[ "$method" == POST && "$path" == /update ]]; then
  # Only accept the form on this page, not cross-site posts from other websites.
  if [[ -n "$origin" && "$origin" != "http://$host" ]]; then
    respond "403 Forbidden" text/plain "cross-site request refused"$'\n'
    exit 0
  fi
  systemctl start --no-block "$UNIT"
  respond "303 See Other" text/plain "" "Location: /"
  exit 0
fi

if [[ "$method" != GET || "$path" != / ]]; then
  respond "404 Not Found" text/plain "not found"$'\n'
  exit 0
fi

# --- Status page.
state="$(systemctl show -p ActiveState --value "$UNIT")"
result="$(systemctl show -p Result --value "$UNIT")"
last="$(systemctl show -p ExecMainStartTimestamp --value "$UNIT")"
log="$(journalctl -u "$UNIT" -n 40 --no-pager -o short-iso 2>&1 | html_escape)"
dash_host="$(printf '%s' "${host%%:*}" | tr -cd 'A-Za-z0-9.-')"

if [[ "$state" == activating || "$state" == active ]]; then
  status="Updating&hellip; (this page refreshes itself)"
  refresh='<meta http-equiv="refresh" content="5">'
  button='<button disabled>Updating&hellip;</button>'
else
  status="Idle. Last run: ${last:-never}, result: ${result:-n/a}"
  refresh=""
  button='<button type="submit">Update now</button>'
fi

body="<!doctype html>
<html><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width\">
<title>Update apps</title>${refresh}
<style>
  body { font-family: system-ui, sans-serif; background: #111827; color: #e5e7eb; margin: 2rem; }
  button { font-size: 1.1rem; padding: .6rem 1.4rem; border: 0; border-radius: .4rem;
           background: #2563eb; color: white; cursor: pointer; }
  button:disabled { background: #4b5563; cursor: default; }
  pre { background: #030712; padding: 1rem; border-radius: .4rem; overflow-x: auto; font-size: .8rem; }
  a { color: #93c5fd; }
</style></head><body>
<h1>Update apps</h1>
<p>Re-pulls every app's image and recreates any container whose image changed
(same as the weekly Sunday refresh). Pi-hole restarting means DNS drops for a few seconds.</p>
<form method=\"post\" action=\"/update\">${button}</form>
<p>${status}</p>
<h2>Log</h2>
<pre>${log}</pre>
<p><a href=\"http://${dash_host}/\">&larr; Dashboard</a></p>
</body></html>
"
respond "200 OK" "text/html; charset=utf-8" "$body"
