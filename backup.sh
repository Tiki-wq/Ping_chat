#!/bin/sh
# Saves a private copy of all of Ping on this Mac: accounts, chats and photos.
# It only reads. Run it once a week with: sh backup.sh
set -e
cd "$(dirname "$0")"
if ! command -v node >/dev/null || [ "$(node -p 'process.versions.node.split(".")[0]')" -lt 20 ]; then
  echo "This needs Node 20 or newer, from https://nodejs.org."; exit 1
fi
[ -d backup/node_modules/pg ] || (cd backup && npm install --silent --no-fund --no-audit)
export PING_FOLDER="${PING_FOLDER:-$HOME/Ping backups}"
ITEM="Ping database"
ask() {
  echo
  echo "This needs the database password of Supabase. You find or reset it at"
  echo "https://supabase.com/dashboard/project/qwhheepefsqezlwxsmbe/database/settings"
  echo "Your Mac keeps it in its Keychain, so you type it only once."
  echo "It stays invisible while you paste it, and it asks twice."
  security add-generic-password -U -a ping -s "$ITEM" -w
}
security find-generic-password -a ping -s "$ITEM" >/dev/null 2>&1 || ask
echo "Copying Ping. This can take a minute."
for TRY in 1 2 3; do
  PING_PASSWORD="$(security find-generic-password -a ping -s "$ITEM" -w)"
  export PING_PASSWORD
  CODE=0; node backup/backup.mjs || CODE=$?
  [ "$CODE" = 3 ] || break
  [ "$TRY" = 3 ] || ask
done
[ "$CODE" = 0 ] || exit "$CODE"
echo "It is in the folder \"Ping backups\" in your home folder."
echo "Everybody's chats are in it, so don't send it to anyone or put it online."
