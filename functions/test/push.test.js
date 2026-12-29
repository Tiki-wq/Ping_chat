import assert from 'node:assert/strict';
import { test } from 'node:test';

import { createPush, preview } from '../push.js';

const NOW = 1_800_000_000_000;
const at = (secondsAgo) => ({ toMillis: () => NOW - secondsAgo * 1000 });

/** A tiny Firestore: a map from path to data. */
function setUp(docs, failures = {}) {
  const sent = [];
  const ref = (path) => ({ path, delete: async () => delete docs[path] });
  const snap = (path) => ({
    id: path.split('/').pop(),
    ref: ref(path),
    exists: path in docs,
    data: () => docs[path],
  });
  const db = {
    doc: (path) => ({ ...ref(path), get: async () => snap(path) }),
    getAll: async (...refs) => refs.map((r) => snap(r.path)),
    collection: (name) => ({
      where: (field, _, values) => ({
        get: async () => {
          assert.ok(values.length <= 30);
          const paths = Object.keys(docs).filter(
            (p) => p.startsWith(`${name}/`) && values.includes(docs[p][field]));
          return { docs: paths.map(snap) };
        },
      }),
    }),
  };
  const messaging = {
    sendEach: async (messages) => {
      assert.ok(messages.length <= 500);
      sent.push(...messages);
      return {
        responses: messages.map((m) =>
          failures[m.token]
            ? { success: false, error: { code: failures[m.token] } }
            : { success: true }),
      };
    },
  };
  return { push: createPush(db, messaging, () => NOW), sent, docs };
}

const people = {
  'devices/a-phone': { uid: 'a' },
  'devices/b-phone': { uid: 'b' },
  'devices/b-tablet': { uid: 'b' },
  'devices/c-phone': { uid: 'c' },
};
const pair = { members: ['a', 'b'], names: { a: 'Amina', b: 'Bola' }, isGroup: false, title: '' };
const group = {
  members: ['a', 'b', 'c'],
  names: { a: 'Amina', b: 'Bola', c: 'Chidi' },
  isGroup: true,
  title: 'Team',
};
const tokens = (sent) => sent.map((m) => m.token);

test('a message reaches every phone of the other person, not the sender', async () => {
  const { push, sent } = setUp({ ...people, 'conversations/a_b': pair });
  await push.messageSent('a_b', 'm1', { senderId: 'a', text: 'Hello' });
  assert.deepEqual(tokens(sent), ['b-phone', 'b-tablet']);
  assert.deepEqual(sent[0].notification, { title: 'Amina', body: 'Hello' });
  assert.deepEqual(sent[0].data, { type: 'message', conversationId: 'a_b', to: 'b' });
});

test('a group message names the group and skips people who blocked the sender', async () => {
  const { push, sent } = setUp({
    ...people,
    'conversations/g': group,
    'users/b/blocks/a': {},
  });
  await push.messageSent('g', 'm1', { senderId: 'a', text: 'Hello' });
  assert.deepEqual(tokens(sent), ['c-phone']);
  assert.deepEqual(sent[0].notification, { title: 'Team', body: 'Amina: Hello' });
});

test('a group without a name shows the other people', async () => {
  const { push, sent } = setUp({ ...people, 'conversations/g': { ...group, title: '' } });
  await push.messageSent('g', 'm1', { senderId: 'a', text: 'Hello' });
  assert.equal(sent.find((m) => m.token === 'c-phone').notification.title, 'Amina, Bola');
});

test('notices are silent, and disappearing messages stay private', async () => {
  const { push, sent } = setUp({ ...people, 'conversations/a_b': pair });
  await push.messageSent('a_b', 'm1', { senderId: 'a', text: 'x', notice: true });
  assert.equal(sent.length, 0);
  assert.equal(preview({ text: 'secret', expiresAt: at(-60) }), 'Disappearing message');
  assert.equal(preview({ text: '', voice: {} }), 'Voice message');
});

test('long messages fit in a notification', async () => {
  const { push, sent } = setUp({ ...people, 'conversations/a_b': pair });
  await push.messageSent('a_b', 'm1', { senderId: 'a', text: '👍'.repeat(4000) });
  assert.ok(Buffer.byteLength(JSON.stringify(sent[0])) < 4096);
});

test('phones without Ping are forgotten, others are kept', async () => {
  const { push, docs } = setUp(
    { ...people, 'conversations/a_b': pair },
    {
      'b-phone': 'messaging/registration-token-not-registered',
      'b-tablet': 'messaging/internal-error',
    },
  );
  await push.messageSent('a_b', 'm1', { senderId: 'a', text: 'Hello' });
  assert.ok(!('devices/b-phone' in docs));
  assert.ok('devices/b-tablet' in docs);
});

test('large groups are split up', async () => {
  const members = Array.from({ length: 50 }, (_, i) => `p${i}`);
  const docs = { 'conversations/g': { ...group, members } };
  for (const id of members) {
    for (let i = 0; i < 12; i++) docs[`devices/${id}-${i}`] = { uid: id };
  }
  const { push, sent } = setUp(docs);
  await push.messageSent('g', 'm1', { senderId: 'p0', text: 'Hello' });
  assert.equal(sent.length, 49 * 12);
});

const call = {
  callerId: 'a',
  callerName: 'Amina',
  calleeId: 'b',
  conversationId: 'a_b',
  video: true,
  status: 'ringing',
  createdAt: at(2),
};

test('a call rings, and turns into a missed call', async () => {
  const { push, sent } = setUp({ ...people, 'calls/1': call });
  await push.callStarted('1');
  assert.equal(sent[0].notification.body, 'Incoming video call');
  assert.equal(sent[0].android.notification.channelId, 'calls');
  sent.length = 0;
  await push.callChanged('1', call, { ...call, status: 'missed' });
  assert.equal(sent[0].notification.body, 'Missed video call');
  assert.equal(sent[0].android.notification.channelId, 'messages');
  assert.equal(sent[0].android.notification.tag, '1');
});

test('a call that is over, old or from a blocked person does not ring', async () => {
  for (const docs of [
    { 'calls/1': { ...call, status: 'missed' } },
    { 'calls/1': { ...call, createdAt: at(90) } },
    { 'calls/1': call, 'users/b/blocks/a': {} },
  ]) {
    const { push, sent } = setUp({ ...people, ...docs });
    await push.callStarted('1');
    assert.equal(sent.length, 0);
  }
});

test('answered, declined and finished calls are not missed', async () => {
  const { push, sent } = setUp({ ...people });
  await push.callChanged('1', call, { ...call, status: 'accepted' });
  await push.callChanged('1', call, { ...call, status: 'declined' });
  await push.callChanged('1', { ...call, status: 'accepted' }, { ...call, status: 'ended' });
  assert.equal(sent.length, 0);
});

test('a group call rings once, when it is started', async () => {
  const groupCall = { id: 'x', by: 'a', video: false, startedAt: at(1) };
  const { push, sent } = setUp({
    ...people,
    'conversations/g': { ...group, groupCall },
    'users/c/blocks/a': {},
  });
  await push.groupCallJoined('g', 'b', { callId: 'x' });
  await push.groupCallJoined('g', 'a', { callId: 'older' });
  assert.equal(sent.length, 0);
  await push.groupCallJoined('g', 'a', { callId: 'x' });
  assert.deepEqual(tokens(sent), ['b-phone', 'b-tablet']);
  assert.deepEqual(sent[0].notification, { title: 'Team', body: 'Amina started a voice call' });
  assert.equal(sent[0].data.type, 'call');
});

test('deleting an account forgets its phones', async () => {
  const { push, docs } = setUp({ ...people });
  await push.accountDeleted('b');
  assert.deepEqual(Object.keys(docs), ['devices/a-phone', 'devices/c-phone']);
});

test('a muted chat sends no message alerts, but calls still ring', async () => {
  const { push, sent } = setUp({
    ...people,
    'conversations/a_b': { ...pair, muted: { b: true } },
    'calls/x': {
      status: 'ringing', callerId: 'a', calleeId: 'b', callerName: 'Amina',
      conversationId: 'a_b', video: false, createdAt: at(1),
    },
  });
  await push.messageSent('a_b', 'm1', { senderId: 'a', text: 'Hello' });
  assert.deepEqual(sent, []);
  await push.callStarted('x');
  assert.deepEqual(tokens(sent), ['b-phone', 'b-tablet']);
});

test('an archived chat stays quiet', async () => {
  const { push, sent } = setUp({
    ...people,
    'conversations/a_b': { ...pair, archived: { b: true } },
  });
  await push.messageSent('a_b', 'm1', { senderId: 'a', text: 'Hello' });
  assert.deepEqual(sent, []);
});

test('events and games have their own words', () => {
  assert.equal(preview({ event: { title: 'Beach day' } }), '📅 Beach day');
  assert.equal(preview({ play: { kind: 'whot' } }), '🃏 Whot');
  assert.equal(preview({ play: { kind: 'new one' } }), '🎮 A game');
});

test('a hidden or locked chat says nothing on that phone only', async () => {
  const { push, sent } = setUp({
    ...people,
    'devices/b-phone': { uid: 'b', private: ['a_b'] },
    'conversations/a_b': pair,
  });
  await push.messageSent('a_b', 'm1', { senderId: 'a', text: 'Secret' });
  assert.deepEqual(sent.map((m) => m.notification), [
    { title: 'Ping', body: 'New message' },
    { title: 'Amina', body: 'Secret' },
  ]);
  assert.ok(!JSON.stringify(sent[0]).includes('Secret'));
});
