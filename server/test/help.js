// A server with made up accounts and a database in memory.
import { generateKeyPairSync, sign } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { WebSocket } from 'ws';
import { Auth } from '../auth.js';
import { Rules } from '../rules.js';
import { serve } from '../server.js';
import { openStore, SqliteStore } from '../store.js';
import { decode, encode, isMap } from '../values.js';

export const PROJECT = 'test-project';
const { privateKey, publicKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
const jwk = { ...publicKey.export({ format: 'jwk' }), kid: 'k1' };

export function tokenFor(uid, more = {}, key = privateKey) {
  const now = Math.floor(Date.now() / 1000);
  const text = [{ alg: 'RS256', kid: 'k1' }, {
    aud: PROJECT, iss: `https://securetoken.google.com/${PROJECT}`, sub: uid, iat: now, exp: now + 3600, ...more,
  }].map((p) => Buffer.from(JSON.stringify(p)).toString('base64url')).join('.');
  return `${text}.${sign('RSA-SHA256', Buffer.from(text), key).toString('base64url')}`;
}

export const rules = new Rules(readFileSync(new URL('../../firestore.rules', import.meta.url), 'utf8'));
export const newAuth = () => new Auth(PROJECT, async () => ({ keys: [jwk] }));

/** Set TEST_ORACLE=1 and the DB_ settings to use an empty Oracle database. */
export async function newStore() {
  if (!process.env.TEST_ORACLE) return SqliteStore.open();
  const store = await openStore();
  for (const table of ['ping_docs', 'ping_idx', 'ping_done']) {
    await store.together((run) => run(`delete from ${table}`, {}));
  }
  return store;
}

export const start = async (store) =>
  serve({ store: store ?? await newStore(), rules, auth: newAuth(), project: PROJECT, port: 0, host: '127.0.0.1' });

export const T = { $f: ['time'] };

export class Client {
  static async open(server, uid) {
    const c = new Client();
    c.i = 0;
    c.waiting = new Map();
    c.socket = new WebSocket(`ws://127.0.0.1:${server.port}/live`);
    c.closed = new Promise((done) => c.socket.on('close', done));
    c.socket.on('message', (text) => {
      const m = JSON.parse(text);
      c.waiting.get(m.l ?? m.i)?.(m);
    });
    await new Promise((done, failed) => c.socket.on('open', done).on('error', failed));
    if (uid !== undefined) await c.ask({ do: 'auth', token: uid && tokenFor(uid) });
    return c;
  }

  ask(message) {
    const i = ++this.i;
    return new Promise((done, failed) => {
      this.waiting.set(i, (m) => {
        this.waiting.delete(i);
        if (m.error) failed(Object.assign(new Error(m.message), { code: m.error }));
        else done(m.ok);
      });
      this.socket.send(JSON.stringify({ i, ...message }));
    });
  }

  get(path) { return this.ask({ do: 'get', path }); }
  find(q) { return this.ask({ do: 'find', q }); }
  commit(writes, more) { return this.ask({ do: 'commit', writes, ...more }); }
  set(path, data) { return this.commit([{ path, kind: 'set', data }]); }
  delete(path) { return this.commit([{ path, kind: 'delete' }]); }
  update(path, map) {
    return this.commit([{ path, kind: 'update', fields: Object.entries(map).map(([k, v]) => [k.split('.'), v]) }]);
  }

  /** Follows something. [docs] is what the app would show now. */
  async listen(target, have) {
    const i = ++this.i;
    const l = { docs: {}, news: 0, error: null, i };
    let first;
    const ready = new Promise((done) => { first = done; });
    this.waiting.set(i, (m) => {
      l.news++;
      if (m.error) l.error = m.error;
      for (const path of m.gone ?? []) delete l.docs[path];
      for (const [path, version, data] of m.set ?? []) l.docs[path] = { version, data };
      l.last = m;
      first();
    });
    this.socket.send(JSON.stringify({ i, do: 'listen', have, ...(typeof target === 'string' ? { path: target } : { q: target }) }));
    await ready;
    return l;
  }

  close() { this.socket.close(); return this.closed; }
}

export async function until(test) {
  for (let i = 0; i < 200; i++) {
    if (test()) return;
    await new Promise((done) => setTimeout(done, 10));
  }
  throw new Error('This did not happen in time.');
}

export async function signUp(server, uid, name) {
  const c = await Client.open(server, uid);
  await c.commit([
    { path: `usernames/${name.toLowerCase()}`, kind: 'set', data: { uid } },
    { path: `users/${uid}`, kind: 'set', data: { name, username: name.toLowerCase() } },
  ]);
  return c;
}

export const chatId = (a, b) => [a, b].sort().join('_');

export async function newChat(client, me, name, other, otherName) {
  const id = chatId(me, other);
  await client.set(`conversations/${id}`, {
    members: [me, other].sort(), names: { [me]: name, [other]: otherName }, title: '', isGroup: false,
    lastText: '', lastSenderId: '', unread: {}, lastRead: {}, typing: {}, updatedAt: T,
  });
  return `conversations/${id}`;
}

export const message = (from, text, more = {}) =>
  ({ senderId: from, text, sentAt: T, reactions: {}, unsent: false, ...more });

export { decode, encode, isMap };
