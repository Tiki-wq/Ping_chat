#!/bin/sh
# Gives the server the key of your own call relay. The key is never saved on
# this computer. Safe to run again, for example with a new key.
set -e
cd "$(dirname "$0")"
if ! command -v node >/dev/null || [ "$(node -p 'process.versions.node.split(".")[0]')" -lt 22 ]; then
  echo "This needs Node 22 or newer. Install the LTS version from https://nodejs.org, then run this again."
  exit 1
fi
trap 'stty echo 2>/dev/null || true' EXIT
trap 'exit 1' INT TERM
printf 'Paste the key ID (Turn Token ID) and press Enter: '
read -r ID
printf 'Paste the secret (API Token) and press Enter. It stays invisible: '
stty -echo 2>/dev/null || true
read -r KEY
stty echo 2>/dev/null || true
echo
ID=$(printf '%s' "$ID" | tr -d '[:space:]')
KEY=$(printf '%s' "$KEY" | tr -d '[:space:]')
case "$ID" in ''|*[!A-Za-z0-9_-]*) echo "That does not look like a key ID. Nothing was changed."; exit 1;; esac
case "$KEY" in ''|*[!A-Za-z0-9._-]*) echo "That does not look like a secret. Nothing was changed."; exit 1;; esac
echo "1. Checking the key with Cloudflare"
API="${RELAY_API:-https://rtc.live.cloudflare.com}"
CODE=$(printf 'header = "Authorization: Bearer %s"\n' "$KEY" | curl -sS -K - -o /dev/null -w '%{http_code}' \
  -H 'Content-Type: application/json' -d '{"ttl": 60}' \
  "$API/v1/turn/keys/$ID/credentials/generate-ice-servers") || CODE="no answer"
if [ "$CODE" != 201 ] && [ "$CODE" != 200 ]; then
  echo "Cloudflare did not accept it ($CODE). Check that the ID and the secret are from the same key. Nothing was changed."
  exit 1
fi
W="npx --yes wrangler@4"
$W whoami 2>/dev/null | grep -q "Account ID" || $W login
echo "2. Updating the server"
sh ./setup.sh
echo "3. Saving the key on the server"
printf '%s' "$ID" | $W secret put RELAY_ID
printf '%s' "$KEY" | $W secret put RELAY_KEY
echo
echo "Relay ready. Now build and publish Ping."
