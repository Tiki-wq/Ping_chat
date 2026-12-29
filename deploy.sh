#!/bin/sh
# Puts the newest Ping online: rules, notifications server and website.
# Safe to run again. Run it with: sh deploy.sh
set -e
cd "$(dirname "$0")"
# Files that older versions had.
rm -f lib/screens/pin_screen.dart lib/widgets/confirm_email.dart
echo "1 of 4: rules"
firebase deploy --only firestore:rules,firestore:indexes
echo "2 of 4: notifications server"
sh notifications/setup.sh
echo "3 of 4: building Ping"
flutter pub get
flutter build web --release
echo "4 of 4: website"
firebase deploy --only hosting
echo "Done. Ping is online."
