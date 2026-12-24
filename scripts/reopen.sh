#!/bin/bash
# Closes Copete if it is open and opens the last build (dist/Copete.app).
set -euo pipefail
cd "$(dirname "$0")/.."

app=dist/Copete.app
if [[ ! -d "$app" ]]; then
    echo "$app does not exist: run ./scripts/build-app.sh first" >&2
    exit 1
fi

pkill -x Copete || true # Not open: nothing to close.
for _ in {1..50}; do
    pgrep -x Copete >/dev/null || break
    sleep 0.1
done
if pgrep -x Copete >/dev/null; then
    echo "Copete did not close after 5 seconds" >&2
    exit 1
fi
open "$app"
