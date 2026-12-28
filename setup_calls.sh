#!/bin/sh
# Adds the microphone and camera permissions that calls need on phones.
# Safe to run more than once.
set -e
if [ -f ios/Runner/Info.plist ]; then
  plutil -replace NSMicrophoneUsageDescription -string "Talk to people in your calls." ios/Runner/Info.plist
  plutil -replace NSCameraUsageDescription -string "Take photos and make video calls." ios/Runner/Info.plist
  echo "iPhone permissions added."
fi
M=android/app/src/main/AndroidManifest.xml
if [ -f "$M" ]; then
  for P in INTERNET CAMERA RECORD_AUDIO MODIFY_AUDIO_SETTINGS ACCESS_NETWORK_STATE; do
    grep -q "android.permission.$P\"" "$M" ||
      perl -0pi -e "s|<application|<uses-permission android:name=\"android.permission.$P\"/>\n    <application|" "$M"
  done
  echo "Android permissions added."
fi
