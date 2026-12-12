#!/usr/bin/env bash
# Ping a dead-man's-switch monitor (e.g. healthchecks.io) to say "the Pi is alive".
# If the pings stop, the monitor alerts you (e.g. via ntfy). Runs from raspi-heartbeat.timer.
# Does nothing until HEALTHCHECK_URL is set in .env.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HEALTHCHECK_URL="$(grep -E '^HEALTHCHECK_URL=' "$REPO_DIR/.env" 2>/dev/null | tail -n1 | cut -d= -f2- || true)"

[[ -n "$HEALTHCHECK_URL" ]] || exit 0
curl -fsS -m 10 --retry 3 -o /dev/null "$HEALTHCHECK_URL"
