#!/bin/sh
# Copies everything from Firebase to Supabase, and compares it. Firebase is
# only read. Run it with:
#
#   sh move/copy.sh THE-KEY-FILE-OF-FIREBASE.json
set -e
cd "$(dirname "$0")/.."
trap 'stty echo 2>/dev/null || true' EXIT
if ! command -v node >/dev/null || [ "$(node -p 'process.versions.node.split(".")[0]')" -lt 20 ]; then
  echo "This needs Node 20 or newer, from https://nodejs.org."; exit 1
fi
# Only puts in what is already on this Mac, to test signing in.
PARTLY=
if [ "$1" = --partly ]; then PARTLY=yes; fi
if [ -z "$PARTLY" ] && [ ! -f "$1" ]; then
  echo "Write the key file of Firebase after the command, or drag it into this window."; exit 1
fi
export FIREBASE_FILE="$1"
export SUPABASE_URL="https://qwhheepefsqezlwxsmbe.supabase.co"
if [ -z "$PARTLY" ]; then
  node move/move.mjs count
  printf '\nCopy them now? Type yes: '; read -r ANSWER
  [ "$ANSWER" = yes ] || { echo "Nothing was copied."; exit 0; }
fi
printf 'Paste the secret key of Supabase and press Enter. It stays invisible: '
stty -echo 2>/dev/null || true
read -r SUPABASE_SECRET
stty echo 2>/dev/null || true
echo
case "$SUPABASE_SECRET" in
  sb_secret_*|eyJ*) ;;
  *) echo "That does not look like the secret key. It starts with sb_secret_. Nothing was copied."; exit 1;;
esac
export SUPABASE_SECRET
if [ -n "$PARTLY" ]; then
  node move/move.mjs upload --fresh --partly
  exit 0
fi
node move/move.mjs download $2
node move/move.mjs upload --fresh
node move/move.mjs check
