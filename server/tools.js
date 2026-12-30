// Things to do by hand. Stop the server first for copy, restore and reindex.
//
//   node tools.js check               is the database there, and how full is it
//   node tools.js copy key.json       copy everything from Firebase
//   node tools.js backup file.gz      save everything in a file
//   node tools.js restore file.gz     and put it back, in an empty database
//   node tools.js reindex             after a change of INDEXES in query.js
import { createSign } from 'node:crypto';
import { createReadStream, createWriteStream, existsSync, readFileSync, renameSync, writeFileSync } from 'node:fs';
import { createInterface } from 'node:readline';
import { Readable } from 'node:stream';
import { pipeline } from 'node:stream/promises';
import { createGunzip, createGzip } from 'node:zlib';
import { parentOf } from './query.js';
import { Rules } from './rules.js';
import { openStore } from './store.js';
import { Bytes, Time, decode, encode, newMap, same } from './values.js';

// Only needed while a call is going on.
const SKIP = ['callers', 'signals', 'candidates'];
const PAGE = 100;

/** Every collection that the rules know. Others can't be used by Ping. */
export function collectionsIn(rules) {
  const names = new Set();
  const walk = (block, path) => {
    for (const inner of block.matches) {
      const parts = [...path, ...inner.parts];
      parts.forEach((p, i) => { if (i % 2 === 1 && i > 2) names.add(p.is); });
      walk(inner, parts);
    }
  };
  // Paths start with /databases/{db}/documents.
  walk(rules.top, []);
  return [...names].filter((n) => n && !SKIP.includes(n)).sort();
}

export function fromFirestore(value) {
  const [kind] = Object.keys(value);
  const v = value[kind];
  switch (kind) {
    case 'nullValue': return null;
    case 'stringValue': case 'booleanValue': return v;
    case 'integerValue': case 'doubleValue': return Number(v);
    case 'bytesValue': return new Bytes(v);
    case 'timestampValue': {
      const [, seconds, part = ''] = /^(.*?)(?:\.(\d+))?Z$/.exec(v);
      return new Time(Date.parse(`${seconds}Z`) * 1000 + Number(part.padEnd(6, '0').slice(0, 6)));
    }
    case 'arrayValue': return (v.values ?? []).map(fromFirestore);
    case 'mapValue': return mapFromFirestore(v.fields);
  }
  throw new Error(`Ping does not use values of the kind ${kind}.`);
}

function mapFromFirestore(fields = {}) {
  const map = newMap();
  for (const [key, value] of Object.entries(fields)) map[key] = fromFirestore(value);
  return map;
}

/** Signs in with the key file of a service account. */
function signerFor(key) {
  let token;
  let until = 0;
  return async () => {
    if (Date.now() < until) return token;
    const now = Math.floor(Date.now() / 1000);
    const text = [{ alg: 'RS256', typ: 'JWT' }, {
      iss: key.client_email, aud: key.token_uri, iat: now, exp: now + 3600,
      scope: 'https://www.googleapis.com/auth/datastore',
    }].map((p) => Buffer.from(JSON.stringify(p)).toString('base64url')).join('.');
    const assertion = `${text}.${createSign('RSA-SHA256').update(text).sign(key.private_key, 'base64url')}`;
    const answer = await fetch(key.token_uri, {
      method: 'POST',
      body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion }),
    });
    if (!answer.ok) throw new Error(`Google did not accept the key file: ${await answer.text()}`);
    token = (await answer.json()).access_token;
    until = Date.now() + 50 * 60e3;
    return token;
  };
}

/**
 * Copies page by page and remembers how far it got, so it can go on later.
 * Running it again after it finished copies what has changed. It does not
 * notice what was deleted in the meantime.
 */
export async function copy({ store, rules, key, progressFile, base = 'https://firestore.googleapis.com', log = console.log }) {
  const sign = signerFor(key);
  const root = `projects/${key.project_id}/databases/(default)/documents`;
  let progress = existsSync(progressFile) ? JSON.parse(readFileSync(progressFile, 'utf8')) : {};
  if (progress.finished) progress = {};
  const note = () => {
    writeFileSync(`${progressFile}.new`, JSON.stringify(progress));
    renameSync(`${progressFile}.new`, progressFile);
  };
  const total = { read: 0, saved: 0 };
  for (const collection of collectionsIn(rules)) {
    const at = (progress[collection] ??= { last: null, done: false });
    let read = 0;
    while (!at.done) {
      const answer = await fetch(`${base}/v1/${root}:runQuery`, {
        method: 'POST',
        headers: { authorization: `Bearer ${await sign()}`, 'content-type': 'application/json' },
        body: JSON.stringify({ structuredQuery: {
          from: [{ collectionId: collection, allDescendants: true }],
          orderBy: [{ field: { fieldPath: '__name__' } }],
          ...(at.last && { startAt: { values: [{ referenceValue: at.last }], before: false } }),
          limit: PAGE,
        } }),
      });
      if (answer.status === 429) {
        note();
        log('Firebase has reached its limit for today. Run this again tomorrow and it goes on from here.');
        return { ...total, finished: false };
      }
      if (!answer.ok) throw new Error(`Firebase answered ${answer.status}: ${await answer.text()}`);
      const docs = (await answer.json()).filter((r) => r.document).map((r) => r.document);
      const paths = docs.map((d) => d.name.slice(root.length + 1));
      const old = await store.load(paths);
      const version = Date.now() * 1000;
      const changes = docs.map((d, i) => ({
        path: paths[i], before: old.get(paths[i])?.data ?? null, after: mapFromFirestore(d.fields), version,
      })).filter((c) => !same(c.before, c.after));
      if (changes.length) await store.save(changes);
      read += docs.length;
      total.read += docs.length;
      total.saved += changes.length;
      if (docs.length) at.last = docs.at(-1).name;
      at.done = docs.length < PAGE;
      note();
    }
    if (read) log(`${collection}: ${read}`);
  }
  progress = { finished: true };
  note();
  return { ...total, finished: true };
}

export async function backup(store, file) {
  let count = 0;
  const lines = async function* () {
    for await (const { path, version, data } of store.all()) {
      count++;
      yield `${JSON.stringify([path, version, encode(data)])}\n`;
    }
  };
  // Only you may read it: it holds everybody's messages.
  await pipeline(Readable.from(lines()), createGzip(), createWriteStream(file, { mode: 0o600, flags: 'wx' }));
  return count;
}

export async function restore(store, file) {
  for await (const _ of store.all()) throw new Error('This database is not empty.');
  let count = 0;
  let changes = [];
  const save = async () => {
    if (changes.length) await store.save(changes);
    count += changes.length;
    changes = [];
  };
  const input = createReadStream(file).pipe(createGunzip());
  for await (const line of createInterface({ input })) {
    const [path, version, data] = JSON.parse(line);
    changes.push({ path, version, before: null, after: decode(data) });
    if (changes.length === PAGE) await save();
  }
  await save();
  return count;
}

async function check(store) {
  const counts = new Map();
  let size = 0;
  for await (const doc of store.all()) {
    const collection = parentOf(doc.path).split('/').filter((_, i) => i % 2 === 0).join(' / ');
    counts.set(collection, (counts.get(collection) ?? 0) + 1);
    size += doc.size;
  }
  for (const [name, n] of [...counts].sort()) console.log(`${String(n).padStart(8)}  ${name}`);
  console.log(`The database works. About ${(size / 1024 ** 2).toFixed(1)} MB is used.`);
}

if (import.meta.main) {
  const [what, file] = process.argv.slice(2);
  const needsFile = ['copy', 'backup', 'restore'].includes(what);
  if (!['check', 'copy', 'backup', 'restore', 'reindex'].includes(what) || (needsFile && !file)) {
    console.log('Use: node tools.js check | copy key.json | backup file.gz | restore file.gz | reindex');
    process.exit(1);
  }
  const store = await openStore();
  try {
    if (what === 'check') await check(store);
    if (what === 'reindex') console.log(`${await store.reindex()} documents indexed.`);
    if (what === 'backup') console.log(`${await backup(store, file)} documents saved in ${file}.`);
    if (what === 'restore') console.log(`${await restore(store, file)} documents put back.`);
    if (what === 'copy') {
      const key = JSON.parse(readFileSync(file, 'utf8'));
      if (process.env.PROJECT && key.project_id !== process.env.PROJECT) {
        throw new Error(`This key is for ${key.project_id}, not for ${process.env.PROJECT}.`);
      }
      const rules = new Rules(readFileSync(process.env.RULES ?? new URL('../firestore.rules', import.meta.url), 'utf8'));
      const { read, saved, finished } = await copy({ store, rules, key, progressFile: process.env.PROGRESS ?? 'copy-progress.json' });
      console.log(`${finished ? 'Done. ' : ''}${read} documents read, ${saved} of them new or changed.`);
    }
  } finally {
    await store.close();
  }
}
