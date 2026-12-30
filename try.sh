#!/bin/sh
# Puts this version on a private test link. The real Ping is not touched.
# Run it with: sh try.sh
set -e
cd "$(dirname "$0")"
# Files that the Firebase version had.
rm -f lib/daily_limit.dart lib/firebase_options.dart test/daily_limit_test.dart \
  lib/services/firebase_chat_service.dart
flutter pub get
flutter build web --release
firebase hosting:channel:deploy supabase-test --expires 30d
echo "Done. Open the link after \"Channel URL\"."
