#!/bin/sh
# Puts the newest Ping online: notifications server and website.
# Safe to run again. Run it with: sh deploy.sh
set -e
cd "$(dirname "$0")"
if [ ! -f move/switched ]; then
  echo "Not yet: this is the Supabase version, and your chats are not copied."
  echo "To test it, run: sh try.sh"
  exit 1
fi
echo "1 of 3: notifications server"
sh notifications/setup.sh
echo "2 of 3: building Ping"
flutter pub get
# Phones that still have an older Ping open see this and update themselves.
BUILD=$(date +%s)
flutter build web --release --dart-define=PING_BUILD=$BUILD
echo "$BUILD" > build/web/build.txt
echo "3 of 3: website"
firebase deploy --only hosting
echo "Done. Ping is online."
