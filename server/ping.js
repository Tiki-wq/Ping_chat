// Reads, writes and live updates, each checked against the rules.
//
// Only one of these may run for a database. All writes go through it one
// after the other, which is what keeps two people from undoing each other and
// lets everyone who is watching hear about a change at once.
import { Fill, Refused, Time, encode, isMap, newMap, same } from './values.js';
import {
  belongs, idOf, isDoc, order, parentOf, placeOf, promiseOf,
} from './query.js';

const MAX_DOC = 1_500_000; // Firestore's one megabyte, written as text.
const CACHE_DOCS = 20_000;
const CACHE_SIZE = 20_000; // Pictures are not worth keeping in memory.
const denied = () => new Refused('permission-denied', 'The rules do not allow this.');

export class Ping {
  constructor(store, rules, { now = () => Date.now() * 1000 } = {}) {
    Object.assign(this, { store, rules, now });
    this.version = 0;
    this.cache = new Map();
    this.queue = Promise.resolve();
    this.watching = new Map(); // A path of a document or collection: listeners.
    this.needing = new Map(); // A path a rule looked at: listeners.
  }

  async start() {
    this.version = await this.store.lastVersion();
    return this;
  }

  // --- Reading ---

  remember(path, doc) {
    this.cache.delete(path);
    if (doc && doc.size > CACHE_SIZE) return;
    this.cache.set(path, doc);
    if (this.cache.size > CACHE_DOCS) this.cache.delete(this.cache.keys().next().value);
  }

  /** {version, data}, or null. */
  async read(path) {
    if (this.cache.has(path)) {
      const doc = this.cache.get(path);
      this.remember(path, doc); // Last in the row again.
      return doc;
    }
    const { version } = this;
    const doc = (await this.store.load([path])).get(path) ?? null;
    // Unless something was written in the meantime.
    if (version === this.version) this.remember(path, doc);
    return doc;
  }

  may(user, kind, path, more = {}) {
    return this.rules.allows({
      kind, path, user, time: this.now(),
      load: async (wanted) => (await this.read(wanted))?.data ?? null,
      ...more,
    });
  }

  async get(user, path, seen) {
    if (!isDoc(path)) throw new Refused('invalid-argument', 'Bad path.');
    const doc = await this.read(path);
    if (!await this.may(user, 'get', path, { resource: doc?.data ?? null, seen })) throw denied();
    return doc;
  }

  mayList(user, query, path, resource, seen) {
    // Without a limit there is no number, so a rule that wants one says no.
    const asked = query.limit === null ? {} : { limit: query.limit };
    return this.may(user, 'list', path, { resource, query: asked, seen });
  }

  async mayAsk(user, query, seen) {
    if (!await this.mayList(user, query, `${query.in}/-`, promiseOf(query), seen)) throw denied();
  }

  async find(user, query, seen) {
    await this.mayAsk(user, query, seen);
    const docs = await this.store.find(query);
    for (const { path, data } of docs) {
      if (!await this.mayList(user, query, path, data, seen)) throw denied();
    }
    return docs;
  }

  async count(user, query) {
    await this.mayAsk(user, query);
    return this.store.count(query);
  }

  // --- Writing ---

  /** One write after the other. */
  inTurn(work) {
    const result = this.queue.then(work);
    this.queue = result.catch(() => {});
    return result;
  }

  /**
   * Saves [writes], all or nothing. [reads] are the versions a transaction
   * looked at: if one of those has changed, the app has to try again.
   */
  commit(user, { id, writes, reads = {} }) {
    return this.inTurn(async () => {
      const once = id && `${user?.uid ?? '-'} ${id}`;
      // Asked again because the first answer never arrived.
      if (once && await this.store.wasDone(once)) return;

      const paths = [...new Set([...writes.map((w) => w.path), ...Object.keys(reads)])];
      const before = new Map();
      for (const path of paths) before.set(path, await this.read(path));
      for (const [path, version] of Object.entries(reads)) {
        if ((before.get(path)?.version ?? 0) !== version) throw new Refused('aborted', 'Changed by somebody else.');
      }

      const time = Math.max(this.now(), this.version + 1);
      const after = new Map();
      for (const write of writes) {
        const { path } = write;
        const old = after.has(path) ? after.get(path) : before.get(path)?.data ?? null;
        after.set(path, change(old, write, new Time(time)));
      }

      const load = async (path, isAfter) => (isAfter && after.has(path)
        ? after.get(path) : (await this.read(path))?.data ?? null);
      const changes = [];
      for (const [path, data] of after) {
        const old = before.get(path)?.data ?? null;
        const kind = !data ? 'delete' : old ? 'update' : 'create';
        const isAllowed = await this.may(user, kind, path, { resource: old, after: data, time, load });
        if (!isAllowed) throw denied();
        if (same(old, data)) continue;
        const size = data ? Buffer.byteLength(JSON.stringify(encode(data))) : 0;
        if (size > MAX_DOC) throw new Refused('invalid-argument', 'This is too large.');
        changes.push({ path, before: old, after: data, version: time, size });
      }
      if (!changes.length && !once) return;

      try {
        await this.store.save(changes, once);
      } catch (error) {
        // Nobody knows whether it was saved, so forget what we think we know
        // and let everyone connect again.
        this.cache.clear();
        this.onLost?.();
        throw error;
      }
      this.version = time;
      for (const { path, after: data, version, size } of changes) {
        this.remember(path, data && { path, data, version, size });
      }
      changes.forEach((c) => this.tell(c));
    });
  }

  // --- Watching ---

  tell(change) {
    for (const key of [change.path, parentOf(change.path)]) {
      for (const listener of this.watching.get(key) ?? []) listener.next(() => listener.changed(change));
    }
    for (const listener of this.needing.get(change.path) ?? []) listener.next(() => listener.recheck());
  }

  /**
   * Follows a document (a path) or a query. [have] are the versions the app
   * still has from before its connection broke. [send] gets {set, gone}.
   */
  listen(user, target, have, send, fail) {
    const listener = new Listener(this, user, target, have, send, fail);
    listener.next(() => listener.load(true));
    return listener;
  }
}

const join = (map, key, item) => {
  if (!map.has(key)) map.set(key, new Set());
  map.get(key).add(item);
};
const part = (map, key, item) => {
  const all = map.get(key);
  all?.delete(item);
  if (all?.size === 0) map.delete(key);
};

class Listener {
  constructor(ping, user, target, have, send, fail) {
    Object.assign(this, { ping, user, send, fail });
    if (typeof target === 'string') this.path = target;
    else this.query = target;
    this.docs = new Map(Object.entries(have ?? {}).map(([path, version]) => [path, { version }]));
    this.seen = new Set();
    this.base = 0; // Changes up to this version are in what was loaded.
    this.work = Promise.resolve();
    this.isOver = false;
    join(ping.watching, this.path ?? this.query.in, this);
  }

  next(work) {
    this.work = this.work.then(() => (this.isOver ? undefined : work())).catch((error) => {
      if (this.isOver) return;
      this.stop();
      this.fail(error);
    });
  }

  stop() {
    this.isOver = true;
    part(this.ping.watching, this.path ?? this.query.in, this);
    for (const path of this.seen) part(this.ping.needing, path, this);
  }

  /** Runs a check and remembers which documents it depended on. */
  async checking(check) {
    const seen = new Set();
    const result = await check(seen);
    for (const path of seen) {
      if (this.isOver || this.seen.has(path)) continue;
      this.seen.add(path);
      join(this.ping.needing, path, this);
    }
    return result;
  }

  async load(isFirst = false) {
    const base = this.ping.version;
    const { ping, user, path, query } = this;
    const found = await this.checking(async (seen) => (path
      ? [await ping.get(user, path, seen)].filter(Boolean)
      : ping.find(user, query, seen)));
    if (this.isOver) return;
    this.base = base;
    const set = found.filter((d) => this.docs.get(d.path)?.version !== d.version);
    const now = new Map(found.map((d) => [d.path, this.entry(d)]));
    const gone = [...this.docs.keys()].filter((p) => !now.has(p));
    this.docs = now;
    if (isFirst || set.length || gone.length) this.send({ set, gone });
  }

  entry({ path, data, version }) {
    return { version, place: this.query && placeOf(this.query, path, data) };
  }

  async changed({ path, after, version }) {
    if (version <= this.base) return;
    const had = this.docs.get(path);
    if (had && had.version >= version) return;
    const { query, docs } = this;
    const doc = { path, data: after, version };
    if (!query) {
      if (!await this.mayStill(after)) throw denied();
      if (after) docs.set(path, this.entry(doc));
      else docs.delete(path);
      return this.send(after ? { set: [doc], gone: [] } : { set: [], gone: [path] });
    }
    const isIn = after !== null && belongs(query, path, after);
    if (!isIn && !had) return;
    const isFull = query.limit !== null && docs.size >= query.limit;
    if (!isIn) {
      // The next one in the row moves up.
      if (isFull) return this.load();
      docs.delete(path);
      return this.send({ set: [], gone: [path] });
    }
    const isAllowed = await this.checking((seen) =>
      this.ping.mayList(this.user, query, path, after, seen));
    if (!isAllowed) throw denied();
    const entry = this.entry(doc);
    if (had && isFull && order(query, had.place, entry.place) !== 0) return this.load();
    docs.set(path, entry);
    const gone = [];
    if (query.limit !== null && docs.size > query.limit) {
      let last = null;
      for (const [p, e] of docs) if (!last || order(query, e.place, docs.get(last).place) > 0) last = p;
      docs.delete(last);
      if (last === path) return;
      gone.push(last);
    }
    this.send({ set: [doc], gone });
  }

  mayStill(data) {
    return this.checking((seen) =>
      this.ping.may(this.user, 'get', this.path, { resource: data, seen }));
  }

  /** Something a rule depends on has changed, such as who is in a chat. */
  async recheck() {
    if (this.path) {
      if (!await this.mayStill((await this.ping.read(this.path))?.data ?? null)) throw denied();
      return;
    }
    // Only if the short check is not enough, everything is looked at again.
    await this.checking((seen) => this.ping.mayAsk(this.user, this.query, seen));
  }
}

// --- What a write does ------------------------------------------------------

function change(old, { path, kind, data, fields }, time) {
  switch (kind) {
    case 'delete': return null;
    case 'set': return filled(data, undefined, time);
    case 'merge': return merged(old ?? newMap(), data, time);
  }
  if (!old) throw new Refused('not-found', `${idOf(path)} is not there.`);
  const next = copy(old);
  for (const [names, value] of fields) {
    let map = next;
    for (const name of names.slice(0, -1)) {
      if (!Object.hasOwn(map, name) || !isMap(map[name])) map[name] = newMap();
      map = map[name];
    }
    put(map, names.at(-1), value, time);
  }
  return next;
}

/** Copies the maps, which are changed in place. Other values never are. */
function copy(value) {
  if (!isMap(value)) return value;
  const map = newMap();
  for (const key of Object.keys(value)) map[key] = copy(value[key]);
  return map;
}

function put(map, key, value, time) {
  if (value instanceof Fill && value.kind === 'delete') delete map[key];
  else map[key] = filled(value, map[key], time);
}

function merged(old, data, time) {
  const next = copy(old);
  for (const key of Object.keys(data)) {
    const value = data[key];
    if (isMap(value) && Object.keys(value).length) {
      next[key] = merged(isMap(next[key]) ? next[key] : newMap(), value, time);
    } else put(next, key, value, time);
  }
  return next;
}

function filled(value, old, time) {
  if (value instanceof Fill) {
    const list = Array.isArray(old) ? old : [];
    switch (value.kind) {
      case 'time': return time;
      case 'add': return (typeof old === 'number' ? old : 0) + value.value;
      case 'union':
        return value.value.reduce((all, v) => (all.some((o) => same(o, v)) ? all : [...all, v]), list);
      case 'remove': return list.filter((o) => !value.value.some((v) => same(o, v)));
    }
    throw new Refused('invalid-argument', 'Delete only works in an update.');
  }
  if (Array.isArray(value)) return value.map((v) => filled(v, undefined, time));
  if (!isMap(value)) return value;
  const map = newMap();
  for (const key of Object.keys(value)) map[key] = filled(value[key], undefined, time);
  return map;
}
