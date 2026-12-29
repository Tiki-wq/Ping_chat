# Ping

A real-time messaging app built with Flutter and Firebase.

One-to-one and group chats, photos, replies, reactions, typing dots, read receipts, unsend, search, and light and dark mode.

## 1. Run the demo

You need Flutter 3.22 or newer. Inside this folder, run:

```
flutter create . --project-name ping_chat --org com.peterolajide
flutter pub get
flutter run
```

The first command adds the `android` and `ios` folders. It keeps the code that is already here.

The demo uses sample people who answer automatically. Everything resets when you restart it.

For iPhone, add these to `ios/Runner/Info.plist`, or the app closes when you pick a photo:

```xml
<key>NSPhotoLibraryUsageDescription</key>
<string>Choose photos to send in your chats.</string>
<key>NSCameraUsageDescription</key>
<string>Take photos to send in your chats.</string>
```

## 2. Turn on real messaging

1. Create a project at https://console.firebase.google.com.
2. In **Authentication**, turn on **Email/Password**.
3. In **Firestore Database**, create a database in production mode.
4. Connect the app (the first command needs Node.js):

   ```
   npm install -g firebase-tools
   firebase login
   dart pub global activate flutterfire_cli
   flutterfire configure
   ```

   This replaces `lib/firebase_options.dart` with your own settings.
5. Publish the rules and indexes. Friends, call history, mute and archive don't work without them:

   ```
   firebase deploy --only firestore:rules,firestore:indexes
   ```
6. In `lib/config.dart`, change `defaultValue: false` to `defaultValue: true`.
7. Run the app on two devices, create two accounts, and search for the other username.

## 3. Make calls reliable

Phones on different networks often need a relay to reach each other. Ping uses a free shared relay, which is sometimes down. To use your own:

1. Sign up at https://dashboard.metered.ca and add a TURN credential.
2. Create a file called `relay.json` in this folder. Git ignores it, so the password stays off GitHub:

   ```json
   { "RELAY_USERNAME": "your username", "RELAY_PASSWORD": "your password" }
   ```
3. Add it whenever you run or build the app:

   ```
   flutter run --dart-define-from-file=relay.json
   ```
4. In Ping, open **Privacy and account** and press **Test calls** on both phones.

The login is still inside the finished app, as with any app that uses a relay this way, so set a usage limit on the relay account.

The demo has no calls. To hear about calls while Ping is closed, turn on notifications below.

## 4. Turn on notifications

The web app shows messages and calls while Ping is closed. A small server on Cloudflare's free plan sends them, so Firebase can stay on its free plan. You need Node 22 or newer.

```
sh notifications/setup.sh
```

This puts the server online and saves its address in `lib/push_config.dart`. Run it again after every change in `notifications/`. Then publish the web app again.

- Everyone turns notifications on for each device: in the strip above the chats, or in **Me**.
- On an iPhone, Ping must be on the Home Screen first (iOS 16.4 or newer).
- Muted and archived chats send nothing. Hidden chats never show a name or text.
- The Android and iPhone apps don't get notifications yet.

## How the code is organised

| Path | What it does |
| --- | --- |
| `lib/services/chat_service.dart` | The list of everything a backend must do |
| `lib/services/demo_chat_service.dart` | Sample data for the demo |
| `lib/services/firebase_chat_service.dart` | Real accounts and messages |
| `lib/services/push.dart` | Turns notifications on, and opens the one you tapped |
| `notifications/` | The Cloudflare server that sends notifications |
| `lib/screens/` | Sign in, chat list, new chat, conversation |
| `lib/widgets/` | Bubbles, message box, reactions, avatars |
| `firestore.rules` | Who may read and change what |
| `firestore.indexes.json` | What Firestore needs to list past calls |

## Put the web app online

```
flutter build web --release
firebase deploy --only hosting
```

## Before a public launch

- **Notifications:** turn them on with the steps above, and try them on real phones.
- **Encryption:** chats are private to their members, but not end-to-end encrypted. The Firebase project owner can read them.
- **Accounts:** add password reset, account deletion, and blocking and reporting. App stores expect these.
- **Photos:** they are stored inside Firestore and limited to 800 KB. Move them to Firebase Storage as you grow.
