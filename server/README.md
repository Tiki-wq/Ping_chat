# Ping on an Oracle database

This small server sits between Ping and a free Oracle database. People still
sign in with Firebase. It reads the same `firestore.rules`, so everybody may
see and change exactly what they could before.

```
Ping  --wss-->  this server  -->  Oracle database (20 GB)
  \--- sign in --->  Firebase
```

Ping keeps using Firebase until you do step 6, so nothing changes before that.

## 1. The server computer

In [Oracle Cloud](https://cloud.oracle.com), create an instance: Ubuntu 24.04,
shape `VM.Standard.A1.Flex` (Always Free). Save the SSH key it offers. Note its
public IP address.

- In its subnet's security list, allow TCP ports 80 and 443 from `0.0.0.0/0`.
- Point a name at the IP address, such as `db.example.com` (an A record).

Oracle can take back free computers that do almost nothing. Moving the account
to Pay As You Go prevents that, and what is Always Free stays free.

## 2. The database

Create an Autonomous Database: Transaction Processing, **Always Free**. For
network access choose "Secure access from allowed IPs" and add the IP address
of step 1. After that, turn off "Require mutual TLS (mTLS)".

Open *Database actions > SQL* and make a user just for Ping, with a password of
your own (at least 12 characters, no quotes):

```sql
create user ping identified by "YOUR-PASSWORD";
grant create session, create table to ping;
alter user ping quota unlimited on data;
```

Under *Database connection*, choose TLS and copy the connection string that
ends in `_tp`.

## 3. Start it

On the server computer:

```bash
curl -fsSL https://get.docker.com | sudo sh
sudo iptables -I INPUT -p tcp -m multiport --dports 80,443 -j ACCEPT && sudo netfilter-persistent save
git clone https://github.com/Tiki-wq/Ping_chat.git && cd Ping_chat/server
cp .env.example .env && chmod 600 .env && nano .env
sudo docker compose up -d --build
```

`https://YOUR-DOMAIN/health` should now say `{"ok":true}`. If not, look at
`sudo docker compose logs ping`.

Never start a second one for the same database: they would not know about each
other's messages.

## 4. Try it

On your own computer, with your domain:

```bash
flutter run -d chrome --dart-define=DATABASE=wss://db.example.com/live
```

The database is still empty, so an existing account can't sign in here yet.
Make a new test account.

## 5. Copy the data

You need a key file: Firebase console > Project settings > Service accounts >
Generate new private key. It opens everything, so delete it afterwards.

Nobody should write in Ping during the copy, or those messages stay behind.
Every document counts as a read in Firebase. On the free plan that is 50,000 a
day, and the copy goes on the next day if you run it again. On the Blaze plan
it is done in one go, for a few cents.

```bash
sudo docker compose stop ping
sudo docker compose run --rm --user root -v "$PWD:/data" -e PROGRESS=/data/copy-progress.json ping node tools.js copy /data/key.json
sudo docker compose run --rm ping node tools.js check
sudo docker compose up -d
sudo rm key.json copy-progress.json
```

## 6. Switch

1. In `lib/database_config.dart`, set the `defaultValue` to
   `wss://YOUR-DOMAIN/live`.
2. In `notifications/wrangler.jsonc`, add `"FIRESTORE": "https://YOUR-DOMAIN"`
   to `vars`, so notifications look in the new database.
3. Run `sh deploy.sh`.

Old copies of Ping that are still open keep using Firebase until they are
reloaded. To go back, undo 1 and 2 and deploy again. What was written in
between stays in Oracle.

## Later

- **After a change of `firestore.rules`:** `git pull`, then
  `sudo docker compose up -d --build`. Always do this together with
  `sh deploy.sh`.
- **Backup**, for example once a week. Keep the file somewhere else too:

  ```bash
  sudo docker compose run --rm --user root -v "$PWD:/data" ping node tools.js backup /data/ping-$(date +%F).gz
  ```

- **A new search or sort order in the app** needs a line in `INDEXES` in
  `query.js`, and then `node tools.js reindex`. The app gets the error
  `failed-precondition` if one is missing.
- **Not the same as Firebase:** without a connection, Ping shows what it
  already loaded, but after closing Ping completely there is nothing to show
  until it is online again.

## Work on it

```bash
npm install
npm test
SQLITE=try.db PROJECT=ping-e0ae9 npm start
```

The last line runs it with a file instead of Oracle. To run the tests in a real
Oracle database, use an **empty** one, because they delete everything in it:
`TEST_ORACLE=1 DB_USER=... DB_PASSWORD=... DB_CONNECT=... npm test`. The
app's side is tested by `flutter test test/oracle_test.dart`.
