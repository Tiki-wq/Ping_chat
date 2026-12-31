#!/bin/sh
# Moves everybody from Firebase to Supabase.
#
#   sh move/switch.sh THE-KEY-FILE-OF-FIREBASE.json
#   sh move/switch.sh pause       only closes Ping, to go on later
#   sh move/switch.sh back        opens the old Ping again
set -e
cd "$(dirname "$0")/.."
SITE=ping-e0ae9
trap 'stty echo 2>/dev/null || true' EXIT

if [ "$1" = back ]; then
  if [ -f move/switched ]; then
    printf 'People already use the new Ping. Going back loses what they wrote there. Type back: '
    read -r ANSWER; [ "$ANSWER" = back ] || exit 1
  fi
  firebase deploy --only firestore:rules --project $SITE
  firebase hosting:clone $SITE:before-move $SITE:live --project $SITE
  rm -f move/switched move/paused
  echo "The old Ping is open again."
  exit 0
fi

if [ -f move/switched ]; then echo "This is already done."; exit 1; fi
if [ "$1" = pause ]; then
  echo "1 of 2: saving the old Ping"
  # Never again once the pause page may be online, or it would replace the backup.
  [ -f move/paused ] || firebase hosting:clone $SITE:live $SITE:before-move --project $SITE
  touch move/paused
  echo "2 of 2: closing Ping"
  firebase deploy --only hosting,firestore:rules --config move/pause/firebase.json --project $SITE
  echo
  echo "Ping is closed. People see the upgrade page, and nothing was deleted."
  echo "To open it again: sh move/switch.sh back"
  exit 0
fi
if [ ! -f "$1" ]; then echo "Write the key file of Firebase after the command."; exit 1; fi
export FIREBASE_FILE="$1"
export SUPABASE_URL="https://qwhheepefsqezlwxsmbe.supabase.co"

printf 'Paste the secret key of Supabase and press Enter. It stays invisible: '
stty -echo 2>/dev/null || true
read -r SUPABASE_SECRET
stty echo 2>/dev/null || true
echo
case "$SUPABASE_SECRET" in
  sb_secret_*|eyJ*) ;;
  *) echo "That does not look like the secret key. Nothing was changed."; exit 1;;
esac
export SUPABASE_SECRET

node move/move.mjs ready

echo "1 of 6: getting the new Ping ready. People can still use the old one."
sh notifications/setup.sh
flutter clean >/dev/null
flutter pub get >/dev/null
flutter build web --release
# Only while the old Ping is still open, so the pause page never replaces the backup.
[ -f move/paused ] || firebase hosting:clone $SITE:live $SITE:before-move --project $SITE

printf '\nEverything is ready. Nobody can use Ping from now until it is done. Type pause: '
read -r ANSWER
[ "$ANSWER" = pause ] || { echo "Nothing was changed."; exit 0; }

failed() {
  echo
  echo "It stopped before the switch. Nothing is lost, and the old Ping is still complete."
  echo "To try again:       run the same command again"
  echo "To open the old one: sh move/switch.sh back"
  exit 1
}

echo "2 of 6: pausing the old Ping"
touch move/paused
firebase deploy --only hosting,firestore:rules --config move/pause/firebase.json --project $SITE || failed

echo "3 of 6: waiting for the free reads of Firebase"
N=0
while :; do
  CODE=0; node move/move.mjs count || CODE=$?
  [ $CODE -ne 0 ] || break
  # 75 means that the free reads are used up. Anything else won't get better.
  N=$((N + 1)); { [ $CODE -eq 75 ] && [ $N -lt 180 ]; } || failed
  echo "Not yet. Trying again in 30 seconds."
  sleep "${WAIT:-30}"
done

echo "4 of 6: copying everything"
node move/move.mjs download --fresh || failed
node move/move.mjs upload --fresh || failed

echo "5 of 6: comparing every single record"
node move/move.mjs check || failed

echo "6 of 6: opening the new Ping"
firebase deploy --only hosting --project $SITE || failed
touch move/switched
rm -f move/paused
node move/move.mjs finish || echo "Ping is open, but the copy tool is not locked yet. Tell Claude."
echo
echo "Done. Everybody is on Supabase now: https://ping-chat.masea.com.ng"
