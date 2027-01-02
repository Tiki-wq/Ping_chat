# Ping

A real-time messaging app built with Flutter and Supabase.

**Live: https://ping-chat.masea.com.ng**

- **Chats:** one-to-one and groups, photos, voice and video notes, replies, reactions, polls, events, view once, disappearing and scheduled messages, unsend, search
- **Calls:** voice and video, one-to-one and in groups
- **Stories, communities, friends and invitations**
- **Public profiles** with pictures, at an address such as `ping-chat.masea.com.ng/@amina`. Off until somebody turns it on.
- **Games in a chat:** Whot, Ludo, Naija trivia, Guess the song, Pidgin charades and Word tiles
- **Your own stickers**, chat themes, hidden and locked chats, light and dark mode
- **Admin page:** who is online, who joined, reports, feedback and verified badges. It never shows what people write to each other.
- **Private by design:** the database checks every read and write, with more than 430 automatic checks of those rules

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

1. Create a project at https://supabase.com/dashboard.
2. Run the files in `supabase/migrations` in order, in the SQL Editor.
3. Under Authentication, in the Email settings, turn off **Confirm email**.
4. Put the address and the publishable key of the project in `lib/supabase_config.dart`.

The app only calls a few functions of the database, and they check who may see or change what. To test those rules, run `npm install && npm test` in `supabase/tests`.

## 3. Make calls reliable

Phones on different networks often need a relay to reach each other. Ping has its own on Cloudflare, with 1,000 GB free each month. Without it, calls use a free shared relay, which is sometimes down.

1. In the Cloudflare dashboard, open **Realtime**, then **TURN Server**, and create a TURN key.
2. Run this, and paste the key's ID and secret when it asks:

   ```
   sh notifications/relay.sh
   ```
3. Publish the web app again.
4. In Ping, open **Privacy and account** and press **Test calls** on both phones. It says which relay was used.

The secret stays on the server. The app only gets a login that ends after a day. Never put the secret in this folder or on GitHub.

The demo has no calls. To hear about calls while Ping is closed, turn on notifications below.

## 4. Turn on notifications

The web app shows messages and calls while Ping is closed. A small server on Cloudflare's free plan sends them, so it stays free. You need Node 22 or newer.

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
| `lib/db` | The database: live updates, offline changes and signing in |
| `supabase` | Tables, privacy rules and their tests |
| `lib/services/online_chat_service.dart` | Real accounts and messages |
| `lib/services/push.dart` | Turns notifications on, and opens the one you tapped |
| `notifications/` | The Cloudflare server that sends notifications |
| `lib/screens/` | Sign in, chat list, new chat, conversation |
| `lib/games/` | The rules of every game and its questions, without any screens |
| `lib/services/game_service.dart` | Saves games, one move at a time |
| `lib/services/community_service.dart` | Communities for states, schools and more |
| `lib/chat_locks.dart` | Hidden and locked chats, the same on all your devices |
| `lib/widgets/` | Bubbles, message box, reactions, avatars |
| `lib/screens/admin_screen.dart` | The admin page |
| `lib/services/updates.dart` | Opens the newest version when a new one is online |
| `move/` | How everything was moved from Firebase to Supabase. Not needed any more |

## Put the web app online

```
sh deploy.sh
```

This updates the notifications server, builds the app and puts it on Firebase Hosting. Phones that still have an older version open update themselves.

To close Ping for a while, switch on "Closed for an update" under Me, Admin. Everybody else sees "Ping is getting an update", and the database refuses them too. To do it without the app, run this in the SQL editor of Supabase, with `false` to open it again:

```
update ping.settings set closed = true;
```

## Keep robots out

`supabase/migrations/0014_bots.sql` limits how many people one account or one address can look up. Run it in the SQL editor. Two more switches are in the dashboards:

1. **Sign-ups from one address:** in Supabase, open Authentication, Hooks, and choose `before_sign_up` for "Before User Created". It allows 20 new accounts in an hour for each address, and no throwaway emails.
2. **Robot check:** make a free Turnstile widget on Cloudflare for the addresses of Ping. Put its site key in `lib/supabase_config.dart` as `defaultValue` of `turnstileKey`, and run `sh deploy.sh`. After a day, when everybody has the new version, switch on CAPTCHA protection in Supabase under Authentication, Attack Protection, with the secret key. The other way round, nobody can sign in. The phone apps have no such check yet, so don't switch it on once they are in the stores.

## Keep a copy

```
sh backup.sh
```

Saves all accounts, chats and photos in `Ping backups` in your home folder, and checks that nothing is missing. Run it once a week. `sh backup/restore.sh FILE` puts a copy into a new, empty Supabase project. Never put a copy online: everybody's messages are in it.

## Before a public launch

- **Notifications:** turn them on with the steps above, and try them on real phones.
- **Encryption:** chats are private to their members, but not end-to-end encrypted. The owner of the Supabase project can read them.
- **Photos:** they are stored inside the database and limited to 800 KB. Move them to Supabase Storage as you grow.
- **Chat PIN:** it keeps chats away from people who hold your phone. It does not encrypt them.
- **Games:** the cards and words of a game are saved where everyone in the chat could read them with a changed app. Don't play for money.
- **Scheduled messages:** they are kept on the device and go out while Ping is open. Sending them with Ping closed needs a server.
