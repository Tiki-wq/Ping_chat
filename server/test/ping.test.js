import assert from 'node:assert/strict';
import { after, before, test } from 'node:test';
import { generateKeyPairSync } from 'node:crypto';
import {
  Client, PROJECT, T, chatId, message, newChat, newStore, rules, signUp, start, tokenFor, until,
} from './help.js';
import { readQuery, INDEXES } from '../query.js';
import { Rules } from '../rules.js';
import { decode, encode, sortKey } from '../values.js';

const refused = (code = 'permission-denied') => (e) => e.code === code || assert.fail(`${e.code}: ${e.message}`);
let server, ada, bola, chidi, chat;

before(async () => {
  server = await start();
  ada = await signUp(server, 'ada', 'Ada');
  bola = await signUp(server, 'bola', 'Bola');
  chidi = await signUp(server, 'chidi', 'Chidi');
  chat = await newChat(ada, 'ada', 'Ada', 'bola', 'Bola');
});
after(() => server.close());

test('values survive the trip, odd keys included', () => {
  const json = { a: { $t: 1 }, b: { $b: 'aGk=' }, c: { $m: { $x: [1, null, { d: 1.5 }] } }, __proto__x: 'y' };
  assert.deepEqual(JSON.parse(JSON.stringify(encode(decode(json)))), json);
  const sneaky = decode(JSON.parse('{"__proto__": {"admin": true}}'));
  assert.equal(sneaky.admin, undefined);
  assert.throws(() => decode({ $f: ['time'] }));
  assert.throws(() => decode({ $z: 1 }));
});

test('values sort in the right order', () => {
  const row = [null, false, true, -1e9, -1.5, 0, 0.1, 2, 1e15, decode({ $t: 5 }), decode({ $t: 1.7e15 }), '', 'A', 'a', 'ab', 'é', '\uf8ff', '😀'];
  for (let i = 1; i < row.length; i++) assert.ok(Buffer.compare(sortKey(row[i - 1]), sortKey(row[i])) < 0, `${i}`);
});

test('a rules file with something unknown is not accepted', () => {
  const inside = (rule) => `service cloud.firestore { match /databases/{db}/documents { match /a/{b} { allow read: if ${rule}; } } }`;
  assert.throws(() => new Rules(inside('request.time.year() == 2026')), /not supported/);
  assert.throws(() => new Rules(inside('missing()')), /no function/);
  assert.throws(() => new Rules(inside('true &')), /unexpected/);
  assert.ok(new Rules(inside('true')));
});

test('who is asking has to be proven', async () => {
  const c = await Client.open(server);
  await assert.rejects(c.get('users/ada'), refused('unauthenticated'));
  const other = generateKeyPairSync('rsa', { modulusLength: 2048 }).privateKey;
  for (const token of ['x', 'a.b.c', tokenFor('ada', {}, other), tokenFor('ada', { aud: 'x' }),
    tokenFor('ada', { iss: 'x' }), tokenFor('ada', { exp: 5 }), tokenFor(''), tokenFor(undefined)]) {
    await assert.rejects(c.ask({ do: 'auth', token }), refused('unauthenticated'));
  }
  await c.ask({ do: 'auth', token: tokenFor('ada') });
  await assert.rejects(c.ask({ do: 'auth', token: tokenFor('bola') }), refused('invalid-argument'));
  await c.close();
});

test('a username can be taken once, and only for yourself', async () => {
  const c = await Client.open(server, 'eve');
  await assert.rejects(c.commit([
    { path: 'usernames/ada', kind: 'set', data: { uid: 'eve' } },
    { path: 'users/eve', kind: 'set', data: { name: 'Eve', username: 'ada' } },
  ]), refused());
  await assert.rejects(c.set('users/eve', { name: 'Eve', username: 'eve' }), refused());
  await assert.rejects(c.update('users/ada', { name: 'Hacked' }), refused());
  assert.equal(await c.get('users/eve'), null);
  await c.close();
});

test('without an account you see public profiles and nothing else', async () => {
  const c = await Client.open(server, null);
  assert.equal((await c.get('usernames/ada'))[2].uid, 'ada');
  for (const path of ['users/ada', chat, 'follows/ada_bola']) await assert.rejects(c.get(path), refused());
  await assert.rejects(c.find({ in: 'usernames' }), refused());
  assert.equal(await c.get('profiles/chidi'), null);
  await chidi.commit([
    { path: 'users/chidi', kind: 'update', fields: [[['isPublic'], true]] },
    { path: 'profiles/chidi', kind: 'set', data: { name: 'Chidi', username: 'chidi', bio: '', banner: 0 } },
  ]);
  assert.equal((await c.get('profiles/chidi'))[2].name, 'Chidi');
  await chidi.set('users/chidi/pictures/0', { bytes: { $b: 'aGk=' }, at: T });
  assert.equal((await c.find({ in: 'users/chidi/pictures', limit: 6 })).length, 1);
  await assert.rejects(c.find({ in: 'users/chidi/pictures' }), refused());
  await assert.rejects(c.find({ in: 'users/chidi/pictures', limit: 7 }), refused());
  await assert.rejects(chidi.set('users/chidi/pictures/6', { bytes: { $b: 'aGk=' }, at: T }), refused());
  await assert.rejects(ada.find({ in: 'users/bola/pictures', limit: 6 }), refused());
  await c.close();
});

test('messages arrive live, and only for the people in the chat', async () => {
  const q = { in: `${chat}/messages`, by: ['sentAt', true], limit: 3 };
  await assert.rejects(chidi.find(q), refused());
  assert.equal((await chidi.listen(q)).error, 'permission-denied');
  await assert.rejects(chidi.get(chat), refused());
  await assert.rejects(chidi.set(`${chat}/messages/x`, message('chidi', 'Hi')), refused());
  await assert.rejects(ada.set(`${chat}/messages/x`, message('bola', 'I owe Ada money')), refused());
  await assert.rejects(ada.set(`${chat}/messages/x`, { ...message('ada', 'Old'), sentAt: { $t: 5 } }), refused());

  const seen = await bola.listen(q);
  const texts = () => Object.values(seen.docs).sort((a, b) => a.data.sentAt.$t - b.data.sentAt.$t).map((d) => d.data.text);
  for (const n of [1, 2, 3, 4]) await ada.set(`${chat}/messages/m${n}`, message('ada', `Number ${n}`));
  await until(() => texts().join() === 'Number 2,Number 3,Number 4');
  await bola.update(`${chat}/messages/m4`, { 'reactions.bola': '❤️' });
  await until(() => seen.docs[`${chat}/messages/m4`].data.reactions.bola === '❤️');
  await assert.rejects(bola.update(`${chat}/messages/m4`, { 'reactions.ada': 'x' }), refused());
  await assert.rejects(bola.update(`${chat}/messages/m4`, { text: 'Changed' }), refused());
  await ada.update(`${chat}/messages/m4`, { text: 'Number four', edited: true });
  await until(() => texts().at(-1) === 'Number four');
});

test('a document that leaves makes room for the next', async () => {
  const me = 'users/ada/saved';
  for (const n of [1, 2, 3]) await ada.set(`${me}/s${n}`, { conversationId: 'c', from: 'x', chat: 'y', text: `${n}`, at: T });
  const l = await ada.listen({ in: me, by: ['at', true], limit: 2 });
  assert.deepEqual(Object.keys(l.docs).sort(), [`${me}/s2`, `${me}/s3`]);
  await ada.delete(`${me}/s3`);
  await until(() => Object.keys(l.docs).sort().join() === `${me}/s1,${me}/s2`);
});

test('blocking works at once', async () => {
  await bola.set('users/bola/blocks/ada', { name: 'Ada', at: T });
  await assert.rejects(ada.set(`${chat}/messages/no`, message('ada', 'Hello?')), refused());
  await bola.delete('users/bola/blocks/ada');
  await ada.set(`${chat}/messages/yes`, message('ada', 'Hello!'));
});

test('whoever is removed from a group stops hearing from it', async () => {
  const group = 'conversations/group1';
  await ada.set(group, {
    members: ['ada', 'bola', 'chidi'], names: { ada: 'Ada', bola: 'Bola', chidi: 'Chidi' }, title: 'Us',
    isGroup: true, admin: 'ada', lastText: '', lastSenderId: '', unread: {}, lastRead: {}, typing: {}, updatedAt: T,
  });
  const l = await chidi.listen({ in: `${group}/messages`, by: ['sentAt', true], limit: 40 });
  const list = await chidi.listen({ in: 'conversations', where: [['members', 'array-contains', 'chidi']] });
  assert.ok(list.docs[group]);
  await assert.rejects(bola.update(group, { members: { $f: ['remove', ['chidi']] } }), refused());
  await ada.update(group, { members: { $f: ['remove', ['chidi']] } });
  await until(() => l.error === 'permission-denied' && !list.docs[group]);
  await ada.set(`${group}/messages/secret`, message('ada', 'Now we can talk'));
  assert.deepEqual(l.docs, {});
  assert.equal(list.error, null);
});

test('a question that could show the chats of others is refused', async () => {
  await assert.rejects(ada.find({ in: 'conversations', where: [['members', 'array-contains', 'bola']] }), refused());
  await assert.rejects(ada.find({ in: 'conversations' }), refused());
  await assert.rejects(ada.find({ in: 'conversations', where: [['members', 'array-contains', 'nobody']] }), refused());
  await assert.rejects(ada.find({ in: 'friendRequests', where: [['to', '==', 'bola']] }), refused());
  await assert.rejects(ada.ask({ do: 'count', q: { in: 'calls', where: [['calleeId', '==', 'bola']] } }), refused());
  await assert.rejects(ada.find({ in: 'users', where: [['bio', '==', 'x']] }), refused('failed-precondition'));
});

test('people are found by the start of their name', async () => {
  const search = (from, to) => ada.find({ in: 'users', where: [['username', '>=', from], ['username', '<', to]], limit: 5 });
  assert.deepEqual((await search('bo', 'bo\uf8ff')).map((d) => d[0]), ['users/bola']);
  assert.deepEqual(await search('zz', 'zz\uf8ff'), []);
  const byId = await ada.find({ in: 'users', by: ['', false], from: { id: 'b' }, limit: 1 });
  assert.equal(byId[0][0], 'users/bola');
});

test('history goes on where the page ended', async () => {
  const q = { in: `${chat}/messages`, by: ['sentAt', true], limit: 2 };
  const first = await ada.find(q);
  const [path, , data] = first.at(-1);
  const next = await ada.find({ ...q, from: { value: data.sentAt, id: path.split('/').at(-1), after: true } });
  assert.equal(next.length, 2);
  assert.ok(next[0][2].sentAt.$t < data.sentAt.$t);
  assert.equal(await ada.ask({ do: 'count', q: { in: 'follows', where: [['to', '==', 'ada']] } }), 0);
});

test('two people changing the same thing do not undo each other', async () => {
  const game = `${chat}/games/g1`;
  const state = (n) => ({ players: [], status: 'playing', turn: '', state: { n }, scores: {}, winners: [], updatedAt: T });
  await ada.set(game, { kind: 'trivia', startedBy: 'ada', createdAt: T, ...state(0) });
  const add = async (c) => {
    for (;;) {
      const [, version, data] = await c.get(game);
      try {
        return await c.commit([{ path: game, kind: 'update', fields: Object.entries(state(data.state.n + 1)).map(([k, v]) => [[k], v]) }],
          { reads: { [game]: version } });
      } catch (e) {
        refused('aborted')(e);
      }
    }
  };
  await Promise.all(Array.from({ length: 20 }, (_, n) => add(n % 2 ? ada : bola)));
  assert.equal((await ada.get(game))[2].state.n, 20);
});

test('the same write sent twice counts once', async () => {
  const write = { id: 'abcdefghijklmnop1234', writes: [{ path: chat, kind: 'update', fields: [[['unread', 'bola'], { $f: ['add', 1] }]] }] };
  const start = (await ada.get(chat))[2].unread.bola ?? 0;
  await ada.ask({ do: 'commit', ...write });
  await ada.ask({ do: 'commit', ...write });
  assert.equal((await ada.get(chat))[2].unread.bola, start + 1);
});

test('all of a batch is saved or nothing', async () => {
  await assert.rejects(ada.commit([
    { path: 'users/ada', kind: 'update', fields: [[['bio'], 'New']] },
    { path: 'users/bola', kind: 'update', fields: [[['bio'], 'New']] },
  ]), refused());
  assert.equal((await ada.get('users/ada'))[2].bio, undefined);
  await assert.rejects(ada.update('users/ada', { bio: 'x'.repeat(121) }), refused());
  await assert.rejects(ada.update(`${chat}/messages/gone`, { text: 'x' }), refused('not-found'));
});

test('calls ring, and strangers can not listen in', async () => {
  const ringing = await bola.listen({ in: 'calls', where: [['calleeId', '==', 'bola'], ['status', '==', 'ringing']] });
  await ada.set('calls/c1', {
    callerId: 'ada', callerName: 'Ada', calleeId: 'bola', conversationId: chatId('ada', 'bola'),
    video: false, status: 'ringing', offer: { sdp: 'x' }, createdAt: T,
  });
  await until(() => ringing.docs['calls/c1']);
  await assert.rejects(chidi.get('calls/c1'), refused());
  const routes = await ada.listen({ in: 'calls/c1/candidates' });
  await bola.set('calls/c1/candidates/r1', { from: 'bola', candidate: 'y' });
  await until(() => routes.docs['calls/c1/candidates/r1']);
  await bola.update('calls/c1', { status: 'accepted', answer: { sdp: 'z' } });
  await until(() => !ringing.docs['calls/c1']);
  await ada.update('calls/c1', { status: 'ended', offer: { $f: ['delete'] }, answer: { $f: ['delete'] } });
  await assert.rejects(ada.update('calls/c1', { status: 'accepted' }), refused());
  assert.equal((await bola.get('calls/c1'))[2].offer, undefined);
});

test('after a break only what changed is sent again', async () => {
  const q = { in: `${chat}/messages`, by: ['sentAt', true], limit: 40 };
  const l = await bola.listen(q);
  const have = Object.fromEntries(Object.entries(l.docs).map(([p, d]) => [p, d.version]));
  have[`${chat}/messages/never`] = 5;
  await ada.set(`${chat}/messages/late`, message('ada', 'While you were away'));
  const again = await bola.listen(q, have);
  assert.deepEqual(again.last.set.map((d) => d[0]), [`${chat}/messages/late`]);
  assert.deepEqual(again.last.gone, [`${chat}/messages/never`]);
});

test('odd paths and requests do no harm', async () => {
  for (const path of ['users', 'users/../x', 'users/ada/', '/users/ada', 'users/a\u0000b', `users/${'x'.repeat(600)}`, 5, null, {}]) {
    await assert.rejects(ada.get(path), refused('invalid-argument'), String(path));
  }
  await assert.rejects(ada.ask({ do: 'dance' }), refused('invalid-argument'));
  await assert.rejects(ada.commit([{ path: 'users/ada', kind: 'set', data: 5 }]), refused('invalid-argument'));
  await assert.rejects(ada.commit([{ path: 'users/ada', kind: 'update', fields: [[[], 1]] }]), refused('invalid-argument'));
  await assert.rejects(ada.commit([null]), refused('invalid-argument'));
  await assert.rejects(ada.find({ in: 'users', limit: -1 }), refused('invalid-argument'));
  await assert.rejects(ada.find(null), refused('invalid-argument'));
  assert.equal((await ada.get('users/ada'))[2].name, 'Ada');
});

test('the notifications server gets the answers it knows from Firestore', async () => {
  const url = (path, q = '') => `http://127.0.0.1:${server.port}/v1/projects/${PROJECT}/databases/(default)/documents/${path}${q}`;
  const as = (uid) => ({ headers: { authorization: `Bearer ${tokenFor(uid)}` } });
  const answer = await fetch(url(`${chat}/messages/m1`, '?mask.fieldPaths=text&mask.fieldPaths=sentAt&mask.fieldPaths=gif.url'), as('ada'));
  const { fields } = await answer.json();
  assert.deepEqual(Object.keys(fields).sort(), ['sentAt', 'text']);
  assert.deepEqual(fields.text, { stringValue: 'Number 1' });
  assert.ok(Math.abs(Date.parse(fields.sentAt.timestampValue) - Date.now()) < 60e3);
  assert.equal((await fetch(url(chat), as('chidi'))).status, 403);
  assert.equal((await fetch(url(chat))).status, 401);
  assert.equal((await fetch(`http://127.0.0.1:${server.port}/health`)).status, 200);
});

test('everything can be indexed again, and starts again with the same data', async () => {
  const store = await newStore();
  const mine = await start(store);
  if (process.env.TEST_ORACLE) return mine.close();
  const eve = await signUp(mine, 'eve', 'Eve');
  assert.equal(await store.reindex(), 1);
  assert.equal((await eve.find({ in: 'users', where: [['username', '==', 'eve']] })).length, 1);
  await eve.close();
  await mine.close();
});

test('every query is quick to look up', () => {
  for (const [collection, fields] of Object.entries(INDEXES)) {
    for (const field of fields) {
      const q = field.endsWith('[]')
        ? { in: collection, where: [[field.slice(0, -2), 'array-contains', 'x']] }
        : { in: collection, by: [field, true] };
      assert.ok(readQuery(q, decode));
    }
  }
  assert.ok(rules);
});
