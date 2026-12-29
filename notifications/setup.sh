#!/bin/sh
# Puts the notification server online and tells Ping its address.
# Safe to run again, for example after an update.
set -e
cd "$(dirname "$0")"
if ! command -v node >/dev/null || [ "$(node -p 'process.versions.node.split(".")[0]')" -lt 22 ]; then
  echo "This needs Node 22 or newer. Install the LTS version from https://nodejs.org, then run this again."
  exit 1
fi
W="npx --yes wrangler@4"
$W whoami 2>/dev/null | grep -q "Account ID" || $W login
OUT=$(mktemp)
WRANGLER_OUTPUT_FILE_PATH="$OUT" $W deploy
URL=$(grep -oE 'https://[a-zA-Z0-9.-]+\.workers\.dev' "$OUT" | head -1)
rm -f "$OUT"
if [ -z "$URL" ]; then
  echo "The server is online, but its address was not found. Copy the workers.dev address from above and send it to Claude."
  exit 1
fi
printf '/// The server that sends notifications. Written by notifications/setup.sh.\nconst pushServer = '"'%s'"';\n' "$URL" > ../lib/push_config.dart
printf 'Checking'
for i in 1 2 3 4 5 6 7 8 9 10 11 12; do
  if curl -fsS "$URL/key" 2>/dev/null | grep -q '"key"'; then
    echo; echo "Done. Notifications server: $URL"; exit 0
  fi
  printf '.'; sleep 5
done
echo; echo "The address is saved, but it is not answering yet. New addresses can take a few minutes. Try: curl $URL/key"
