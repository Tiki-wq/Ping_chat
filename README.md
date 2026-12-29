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
5. Publish the rules and indexes. Friends, call history, mute, archive, games, events, communities, birthdays and saved messages don't work without them:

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

Notifications tell people about messages and calls while Ping is closed, on Android and iPhone. Nothing is sent until you finish these steps. The web version only shows notifications while Ping is open in another tab, if you turn them on in the **Me** tab. Muted chats send none.

### Send them (needed for both)

1. In the Firebase console, move the project to the **Blaze** plan. Cloud Functions don't run without it. It is pay-as-you-go and needs a card, but includes a free monthly allowance. Set a budget alert at the same time: it emails you, but does not stop the spending.
2. Install the packages, and run the tests:

   ```
   cd functions
   npm install
   npm test
   cd ..
   ```
3. Publish the rules first, then the functions:

   ```
   firebase deploy --only firestore:rules
   firebase deploy --only functions
   ```

   Always use `--only`. A plain `firebase deploy` also tries to publish the functions, and stops with an error if the project is not on Blaze.
4. Build and install the app again on every phone. Sign in and allow notifications.

### iPhone only

You need a paid Apple Developer account. Without it, Ping still runs on an iPhone, but without notifications.

1. In your Apple Developer account, open **Keys** and create a key with **Apple Push Notifications service**. Download the `.p8` file and keep it out of this folder.
2. In the Firebase console, open **Project settings**, **Cloud Messaging**, and upload the key to the iPhone app.
3. Open `ios/Runner.xcworkspace` in Xcode. Under **Runner**, **Signing & Capabilities**, choose your team and add **Push Notifications**.
4. Test on a real iPhone.

### What to expect

- A call shows a notification that plays the ringtone once (the normal sound on iPhone). Tapping it opens Ping, which then rings as usual. It does not fill a locked screen or keep ringing.
- Notifications show the name and the start of the message, also on the lock screen, and pass through Google and Apple. Disappearing messages only say "Disappearing message".
- Unsending a message does not remove a notification that already arrived.
- A phone that is force-stopped in Android's settings gets nothing until Ping is opened again.

## How the code is organised

| Path | What it does |
| --- | --- |
| `lib/services/chat_service.dart` | The list of everything a backend must do |
| `lib/services/demo_chat_service.dart` | Sample data for the demo |
| `lib/services/firebase_chat_service.dart` | Real accounts and messages |
| `lib/services/push.dart` | Saves the phone for notifications, and opens the one you tapped |
| `functions/` | Sends the notifications, from Cloud Functions |
| `lib/screens/` | Sign in, chat list, new chat, conversation |
| `lib/games/` | The rules of every game and its questions, without any screens |
| `lib/services/game_service.dart` | Saves games, one move at a time |
| `lib/services/community_service.dart` | Communities for states, schools and more |
| `lib/chat_locks.dart` | Hidden and locked chats, kept on the device |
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
- **Chat PIN:** it keeps chats away from people who hold your phone. It does not encrypt them, and other devices don't know about it.
- **Games:** the cards and words of a game are saved where everyone in the chat could read them with a changed app. Don't play for money.
- **Scheduled messages:** they are kept on the device and go out while Ping is open. Sending them with Ping closed needs a Cloud Function.
