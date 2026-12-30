// The server between Ping and its database. The app keeps one connection open
// and sends small JSON messages over it:
//
//   {i, do: 'auth', token}              who is asking; renewed every hour
//   {i, do: 'get', path}
//   {i, do: 'find' | 'count', q}        q is explained in query.js
//   {i, do: 'listen', path | q, have}   answers with {l: i, set, gone}
//   {do: 'stop', i}                     the i of the listen
//   {i, do: 'commit', id, writes, reads}
//   {i, do: 'ping'}
//
// Every answer is {i, ok} or {i, error, message}. A listen that ends says
// {l: i, error}.
import { readFileSync } from 'node:fs';
import { createServer } from 'node:http';
import { WebSocketServer } from 'ws';
import { Auth } from './auth.js';
import { Ping } from './ping.js';
import { isDoc, readQuery } from './query.js';
import { Rules } from './rules.js';
import { openStore } from './store.js';
import { Bytes, Refused, Time, decode, encode, isMap } from './values.js';

const MAX_MESSAGE = 12 * 1024 * 1024;
const MAX_LISTENS = 400;
const MAX_WAITING = 64 * 1024 * 1024;
const PER_MINUTE = 3000;

const wrong = (why) => new Refused('invalid-argument', why);
const forApp = ({ path, version, data }) => [path, version, encode(data)];

function readWrites(writes) {
  if (!Array.isArray(writes) || writes.length > 500) throw wrong('Bad writes.');
  return writes.map((write) => {
    const { path, kind, data, fields } = write ?? {};
    if (!isDoc(path) || !['set', 'merge', 'update', 'delete'].includes(kind)) throw wrong('Bad write.');
    if (kind === 'delete') return { path, kind };
    if (kind === 'update') {
      if (!Array.isArray(fields) || !fields.every(([names]) => Array.isArray(names) && names.length &&
          names.every((n) => typeof n === 'string' && n))) throw wrong('Bad fields.');
      return { path, kind, fields: fields.map(([names, value]) => [names, decode(value, { fills: true })]) };
    }
    const map = decode(data, { fills: true });
    if (!isMap(map)) throw wrong('Not a document.');
    return { path, kind, data: map };
  });
}

class Connection {
  constructor(socket, ping, auth) {
    Object.assign(this, { socket, ping, auth, user: null, isKnown: false });
    this.listeners = new Map();
    this.writing = Promise.resolve();
    this.left = PER_MINUTE;
    this.isAlive = true;
    this.hello = setTimeout(() => socket.close(4001, 'Say who you are.'), 15000);
    socket.on('pong', () => { this.isAlive = true; });
    socket.on('message', (text) => this.receive(text));
    socket.on('error', () => socket.terminate());
    socket.on('close', () => this.close());
  }

  send(message) {
    if (this.socket.readyState !== 1) return;
    // Too slow to keep up. It can connect again and catch up.
    if (this.socket.bufferedAmount > MAX_WAITING) return void this.socket.terminate();
    this.socket.send(JSON.stringify(message));
  }

  close() {
    clearTimeout(this.hello);
    clearTimeout(this.ending);
    for (const listener of this.listeners.values()) listener.stop();
    this.listeners.clear();
  }

  async receive(text) {
    let message;
    try {
      message = JSON.parse(text);
    } catch {
      return this.socket.close(1003, 'Not JSON.');
    }
    const i = message?.i;
    if (!Number.isInteger(i)) return void this.socket.close(1003, 'No number.');
    try {
      if (--this.left < 0) throw new Refused('unavailable', 'Too many requests.');
      if (message.do !== 'auth' && !this.isKnown) throw new Refused('unauthenticated', 'Say who you are.');
      const ok = await this.answer(message);
      if (ok !== undefined) this.send({ i, ok });
    } catch (error) {
      const { code, message: why } = tellable(error);
      this.send({ i, error: code, message: why });
    }
  }

  async answer(m) {
    const { ping, user } = this;
    switch (m.do) {
      case 'ping': return true;
      case 'auth': return this.signIn(m.token);
      case 'get': {
        await this.writing; // So that you always see what you just wrote.
        const doc = await ping.get(user, m.path);
        return doc ? forApp({ ...doc, path: m.path }) : null;
      }
      case 'find': {
        const query = readQuery(m.q, decode);
        await this.writing;
        return (await ping.find(user, query)).map(forApp);
      }
      case 'count': {
        const query = readQuery(m.q, decode);
        await this.writing;
        return ping.count(user, query);
      }
      case 'commit': {
        const writes = readWrites(m.writes);
        const reads = m.reads ?? {};
        if (typeof reads !== 'object' || Array.isArray(reads) || !Object.keys(reads).every(isDoc) ||
            Object.keys(reads).length > 100) throw wrong('Bad reads.');
        if (m.id !== undefined && !/^[\w-]{10,60}$/.test(m.id)) throw wrong('Bad id.');
        const saving = ping.commit(user, { id: m.id, writes, reads });
        this.writing = Promise.all([this.writing, saving.catch(() => {})]);
        await saving;
        // The change itself arrives before the news that it was saved.
        await Promise.all([...this.listeners.values()].map((l) => l.work));
        return true;
      }
      case 'listen': {
        if (this.listeners.size >= MAX_LISTENS) throw new Refused('unavailable', 'Too many at once.');
        if (this.listeners.has(m.i)) throw wrong('This number is in use.');
        if (m.path !== undefined && !isDoc(m.path)) throw wrong('Bad path.');
        const target = m.path ?? readQuery(m.q, decode);
        const listener = ping.listen(user, target, m.have,
          ({ set, gone }) => this.send({ l: m.i, set: set.map(forApp), gone }),
          (error) => {
            this.listeners.delete(m.i);
            const { code, message } = tellable(error);
            this.send({ l: m.i, error: code, message });
          });
        this.listeners.set(m.i, listener);
        return undefined;
      }
      case 'stop':
        this.listeners.get(m.i)?.stop();
        this.listeners.delete(m.i);
        return undefined;
    }
    throw wrong('Unknown request.');
  }

  async signIn(token) {
    const user = token === null ? null : await this.auth.check(token);
    if (this.isKnown && user?.uid !== this.user?.uid) throw wrong('Connect again for another account.');
    clearTimeout(this.hello);
    clearTimeout(this.ending);
    this.user = user;
    this.isKnown = true;
    if (user) {
      // A few minutes late is fine, for a phone that was asleep.
      const left = user.claims.exp * 1000 - Date.now() + 5 * 60e3;
      this.ending = setTimeout(() => this.socket.close(4001, 'Sign in again.'), left);
    }
    return true;
  }
}

function tellable(error) {
  if (error instanceof Refused) return error;
  console.error(error);
  // A mistake of ours, so asking again would not help.
  if (error instanceof TypeError || error instanceof RangeError) {
    return { code: 'internal', message: 'Something went wrong.' };
  }
  return { code: 'unavailable', message: 'The database did not answer.' };
}

// --- For the notifications server, which asks like it asked Firestore -------

function likeFirestore(value) {
  if (value === null) return { nullValue: null };
  if (typeof value === 'string') return { stringValue: value };
  if (typeof value === 'boolean') return { booleanValue: value };
  if (typeof value === 'number') {
    return Number.isInteger(value) ? { integerValue: String(value) } : { doubleValue: value };
  }
  if (value instanceof Time) return { timestampValue: new Date(value.us / 1000).toISOString() };
  if (value instanceof Bytes) return { bytesValue: value.base64 };
  if (Array.isArray(value)) return { arrayValue: { values: value.map(likeFirestore) } };
  return { mapValue: fieldsOf(value) };
}
const fieldsOf = (map) => ({
  fields: Object.fromEntries(Object.entries(map).map(([k, v]) => [k, likeFirestore(v)])),
});

function only(data, masks) {
  if (!masks.length) return data;
  const result = {};
  for (const mask of masks) {
    const names = mask.split('.');
    let from = data;
    for (const name of names) from = isMap(from) && Object.hasOwn(from, name) ? from[name] : undefined;
    if (from === undefined) continue;
    let to = result;
    for (const name of names.slice(0, -1)) to = Object.hasOwn(to, name) ? to[name] : (to[name] = {});
    to[names.at(-1)] = from;
  }
  return result;
}

const STATUS = { 'permission-denied': 403, unauthenticated: 401, 'invalid-argument': 400, 'not-found': 404 };

async function http(request, ping, auth, project) {
  const url = new URL(request.url, 'http://localhost');
  if (url.pathname === '/health') {
    await ping.store.read(ping.store.constructor.name === 'OracleStore'
      ? 'select 1 as n from dual' : 'select 1 as n', {});
    return { ok: true };
  }
  const start = `/v1/projects/${project}/databases/(default)/documents/`;
  const pathname = decodeURIComponent(url.pathname);
  if (request.method !== 'GET' || !pathname.startsWith(start)) throw new Refused('not-found', 'Nothing here.');
  const user = await auth.check((request.headers.authorization ?? '').replace('Bearer ', ''));
  const path = pathname.slice(start.length);
  const doc = await ping.get(user, path);
  if (!doc) throw new Refused('not-found', 'Nothing here.');
  return fieldsOf(only(doc.data, url.searchParams.getAll('mask.fieldPaths')));
}

export async function serve({ store, rules, auth, project, port = 8080, host }) {
  const ping = await new Ping(store, rules).start();
  const connections = new Set();
  const server = createServer((request, response) => {
    http(request, ping, auth, project).then((body) => [200, body], (error) => {
      const { code, message } = tellable(error);
      return [STATUS[code] ?? 503, { error: message }];
    }).then(([status, body]) => {
      response.writeHead(status, { 'content-type': 'application/json' });
      response.end(JSON.stringify(body));
    });
  });
  const sockets = new WebSocketServer({
    server, path: '/live', maxPayload: MAX_MESSAGE,
    // Saves data. Not kept between messages, which would cost much memory.
    perMessageDeflate: { threshold: 512, serverNoContextTakeover: true, clientNoContextTakeover: true },
  });
  sockets.on('connection', (socket) => {
    const connection = new Connection(socket, ping, auth);
    connections.add(connection);
    socket.on('close', () => connections.delete(connection));
  });
  ping.onLost = () => connections.forEach((c) => c.socket.close(1012, 'Connect again.'));
  const timers = [
    setInterval(() => connections.forEach((c) => {
      if (!c.isAlive) return c.socket.terminate();
      c.isAlive = false;
      c.socket.ping();
    }), 30e3),
    setInterval(() => connections.forEach((c) => { c.left = PER_MINUTE; }), 60e3),
    setInterval(() => store.forgetDone((Date.now() - 2 * 86400e3) * 1000).catch(console.error), 3600e3),
  ];
  await new Promise((done, failed) => server.once('error', failed).listen(port, host, done));
  return {
    ping,
    port: server.address().port,
    connections,
    async close() {
      timers.forEach(clearInterval);
      connections.forEach((c) => c.socket.terminate());
      sockets.close();
      await new Promise((done) => server.close(done));
      await ping.queue;
      await store.close();
    },
  };
}

if (import.meta.main) {
  const project = process.env.PROJECT;
  if (!project) throw new Error('PROJECT is missing. See server/README.md.');
  const file = process.env.RULES ?? new URL('../firestore.rules', import.meta.url);
  const rules = new Rules(readFileSync(file, 'utf8'));
  let store;
  for (let tries = 1; !store; tries++) {
    try {
      store = await openStore();
    } catch (error) {
      if (tries >= 10 || /missing/.test(error.message)) throw error;
      console.error(`The database did not answer (${error.message}). Trying again.`);
      await new Promise((done) => setTimeout(done, 5000));
    }
  }
  const running = await serve({ store, rules, auth: new Auth(project), project, port: Number(process.env.PORT ?? 8080) });
  console.log(`Ping's database server is ready on port ${running.port}.`);
  for (const signal of ['SIGINT', 'SIGTERM']) {
    process.once(signal, () => running.close().then(() => process.exit(0)));
  }
}
