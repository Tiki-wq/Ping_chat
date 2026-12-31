#!/bin/sh
# Puts a copy into a new, empty Supabase project:
#   sh backup/restore.sh "$HOME/Ping backups/ping-2026-12-31-1400.json.gz"
set -e
cd "$(dirname "$0")/.."
[ -f "$1" ] || { echo "Write the file of the copy after the command, or drag it into this window."; exit 1; }
[ -d backup/node_modules/pg ] || (cd backup && npm install --silent --no-fund --no-audit)
trap 'stty echo 2>/dev/null || true' EXIT
echo "In the new project, press Connect and copy the address under Session pooler."
printf 'Paste it here: '; read -r PING_URL
printf 'The database password of the new project (invisible): '
stty -echo 2>/dev/null || true; read -r PING_PASSWORD; stty echo 2>/dev/null || true; echo
export PING_URL PING_PASSWORD
node backup/restore.mjs "$1"
