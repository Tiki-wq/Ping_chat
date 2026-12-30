import assert from 'node:assert/strict';
import { generateKeyPairSync } from 'node:crypto';
import { mkdtempSync, rmSync, statSync } from 'node:fs';
import { createServer } from 'node:http';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { after, before, test } from 'node:test';
import { rules } from './help.js';
import { SqliteStore } from '../store.js';
import { backup, collectionsIn, copy, restore } from '../tools.js';
import { encode } from '../values.js';

const folder = mkdtempSync(join(tmpdir(), 'ping-'));
const root = 'projects/p1/databases/(default)/documents';
let google, base, key, docs, left;

before(async () => {
  docs = {};
  for (let i = 0; i < 230; i++) {
    docs[`conversations/a_b/messages/m${String(i).padStart(3, '0')}`] = {
      text: { stringValue: `Hi ${i}` }, sentAt: { timestampValue: '2026-12-30T10:00:00.123456789Z' },
      n: { integerValue: '5' }, d: { doubleValue: 1.5 }, none: { nullValue: null },
      image: { bytesValue: 'aGk=' }, list: { arrayValue: {} }, map: { mapValue: { fields: { ok: { booleanValue: true } } } },
    };
  }
  docs['users/a'] = { name: { stringValue: 'Ada' }, username: { stringValue: 'ada' } };
  docs['users/a/friends/b'] = {};
  docs['conversations/a_b/signals/s'] = { to: { stringValue: 'a' } };
  left = 2;
  google = createServer(async (request, response) => {
    let text = '';
    for await (const part of request) text += part;
    if (request.url === '/token') return response.end('{"access_token": "t"}');
    assert.equal(request.headers.authorization, 'Bearer t');
    if (left-- <= 0) return response.writeHead(429).end();
    const { from: [{ collectionId }], startAt, limit } = JSON.parse(text).structuredQuery;
    const found = Object.keys(docs).filter((p) => p.split('/').at(-2) === collectionId).sort()
      .map((p) => `${root}/${p}`).filter((n) => !startAt || n > startAt.values[0].referenceValue).slice(0, limit);
    response.end(JSON.stringify(found.length
      ? found.map((name) => ({ document: { name, fields: docs[name.slice(root.length + 1)] } })) : [{ readTime: 'x' }]));
  });
  await new Promise((done) => google.listen(0, '127.0.0.1', done));
  base = `http://127.0.0.1:${google.address().port}`;
  const { privateKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
  key = { project_id: 'p1', client_email: 'x@p1', token_uri: `${base}/token`, private_key: privateKey.export({ type: 'pkcs8', format: 'pem' }) };
});
after(() => {
  google.close();
  google.closeAllConnections();
  rmSync(folder, { recursive: true });
});

test('every collection in the rules is copied, except those of a running call', () => {
  const names = collectionsIn(rules);
  for (const n of ['users', 'usernames', 'profiles', 'pictures', 'friends', 'conversations', 'messages', 'media', 'games', 'posts', 'private']) {
    assert.ok(names.includes(n), n);
  }
  assert.ok(!names.includes('signals') && !names.includes('documents') && !names.includes('databases'));
});

test('copying goes on where the daily limit stopped it, and a backup holds it all', async () => {
  const store = await SqliteStore.open();
  const options = { store, rules, key, base, progressFile: join(folder, 'progress'), log: () => {} };
  assert.equal((await copy(options)).finished, false);
  left = 7;
  assert.equal((await copy(options)).finished, false);
  left = 1000;
  assert.equal((await copy(options)).finished, true);
  const all = await store.load(Object.keys(docs));
  assert.equal(all.size, Object.keys(docs).length - 1);
  assert.deepEqual(JSON.parse(JSON.stringify(encode(all.get('conversations/a_b/messages/m001').data))), {
    text: 'Hi 1', sentAt: { $t: Date.parse('2026-12-30T10:00:00.123Z') * 1000 + 456 },
    n: 5, d: 1.5, none: null, image: { $b: 'aGk=' }, list: [], map: { ok: true },
  });
  docs['users/a'].name.stringValue = 'Ada Obi';
  const again = await copy(options);
  assert.deepEqual([again.saved, again.finished], [1, true]);

  const file = join(folder, 'all.gz');
  assert.equal(await backup(store, file), 232);
  assert.equal(statSync(file).mode & 0o077, 0);
  await assert.rejects(backup(store, file)); // Never over an older one.
  await assert.rejects(restore(store, file), /not empty/);
  const other = await SqliteStore.open();
  assert.equal(await restore(other, file), 232);
  assert.equal((await other.load(['users/a'])).get('users/a').data.name, 'Ada Obi');
  await store.close();
  await other.close();
});
