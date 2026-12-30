// Copies everything from Firebase to Supabase. It only reads from Firebase.
//
//   node move/move.mjs ready      tries both keys, and changes nothing
//   node move/move.mjs count      says how much there is, for almost no reads
//   node move/move.mjs download   saves everything in move/data on this Mac
//   node move/move.mjs upload     puts it in Supabase
//   node move/move.mjs check      compares every single one
//   node move/move.mjs finish     locks the copying, once people use the new one
//
// It can stop at any moment. Run it again and it goes on where it was.
import { createSign } from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import readline from 'node:readline';

const here = path.join(path.dirname(fileURLToPath(import.meta.url)), 'data');
const say = (...x) => console.log(...x);
const stop = (text, code = 1) => { say('\n' + text); process.exit(code); };
const google = process.env.TEST_GOOGLE;

// What belongs to a call that is going on right now is not worth keeping.
const kinds = ['users', 'usernames', 'private', 'blocks', 'friends',
  'friendRequests', 'follows', 'presence', 'saved', 'communities', 'members',
  'posts', 'stories', 'views', 'conversations', 'messages', 'media', 'games',
  'questions', 'calls', 'reports', 'admins', 'feedback'];
const left = ['signals', 'candidates', 'callers', 'devices'];
const large = new Set(['messages', 'media', 'users']);

const file = (name) => path.join(here, name);
const read = (name, or) =>
  fs.existsSync(file(name)) ? JSON.parse(fs.readFileSync(file(name), 'utf8')) : or;
const write = (name, value) => {
  fs.writeFileSync(file(name) + '.new', JSON.stringify(value, null, 1));
  fs.renameSync(file(name) + '.new', file(name));
};
const pause = (ms) => new Promise((done) => setTimeout(done, ms));

async function fetchAgain(url, options) {
  for (let i = 1; ; i++) {
    try {
      const answer = await fetch(url, options);
      if (answer.status < 500 || i >= 6) return answer;
    } catch (error) {
      if (i >= 6) stop('No connection. Check your internet and run this again.');
    }
    await pause(1000 * i);
  }
}

// ------------------------------------------------------------------ Firebase

let account, pass = { until: 0 };

function openAccount() {
  const name = process.env.FIREBASE_FILE;
  if (!name || !fs.existsSync(name)) stop('The key file of Firebase was not found.');
  account = JSON.parse(fs.readFileSync(name, 'utf8'));
  if (account.type !== 'service_account') stop('That is not the key file of Firebase.');
}

async function token() {
  if (pass.until > Date.now()) return pass.token;
  const now = Math.floor(Date.now() / 1000);
  const part = (x) => Buffer.from(JSON.stringify(x)).toString('base64url');
  const text = part({ alg: 'RS256', typ: 'JWT' }) + '.' + part({
    iss: account.client_email, iat: now, exp: now + 3600,
    aud: 'https://oauth2.googleapis.com/token',
    scope: 'https://www.googleapis.com/auth/cloud-platform',
  });
  const signature = createSign('RSA-SHA256').update(text).sign(account.private_key, 'base64url');
  const answer = await fetchAgain((google ?? 'https://oauth2.googleapis.com') + '/token', {
    method: 'POST',
    headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion: `${text}.${signature}`,
    }),
  });
  const json = await answer.json();
  if (!json.access_token) stop('Firebase did not accept the key file: ' + (json.error_description ?? json.error));
  pass = { token: json.access_token, until: Date.now() + 50 * 60e3 };
  return pass.token;
}

/** The way Ping saves values in Supabase. */
export function pack(value) {
  if ('mapValue' in value) return fields(value.mapValue.fields);
  if ('arrayValue' in value) return (value.arrayValue.values ?? []).map(pack);
  if ('integerValue' in value) return Number(value.integerValue);
  if ('doubleValue' in value) return Number(value.doubleValue);
  if ('timestampValue' in value) {
    const [, second, rest = ''] = /^(.*?)(?:\.(\d+))?Z$/.exec(value.timestampValue);
    return { $t: Date.parse(second + 'Z') * 1000 + Number(rest.padEnd(6, '0').slice(0, 6)) };
  }
  if ('bytesValue' in value) return { $b: value.bytesValue };
  if ('nullValue' in value) return null;
  if ('booleanValue' in value) return value.booleanValue;
  // Postgres can't keep broken letters, such as half an emoji.
  if ('stringValue' in value) return value.stringValue.replaceAll('\0', '').toWellFormed();
  throw new Error('Unknown kind of value: ' + Object.keys(value));
}
const fields = (map) =>
  Object.fromEntries(Object.entries(map ?? {}).map(([k, v]) => [k, pack(v)]));

async function askFirebase(what, body, tries = 0) {
  const root = `projects/${account.project_id}/databases/(default)/documents`;
  const answer = await fetchAgain(
    `${google ?? 'https://firestore.googleapis.com'}/v1/${root}:${what}`, {
      method: 'POST',
      headers: { authorization: `Bearer ${await token()}`, 'content-type': 'application/json' },
      body: JSON.stringify(body),
    });
  if (answer.status === 429) {
    const text = await answer.text();
    // It may only be too much at once, so try smaller and slower first.
    if (tries > 0) return { tooMuch: text };
    stop('Firebase says it is too much:\n  ' + (/"message": *"([^"]*)"/.exec(text)?.[1] ?? text.slice(0, 300)) +
      '\nNothing is lost. Run this again and it goes on where it stopped. If it says\n' +
      '"Quota exceeded" again, that is the limit of today: wait until 9 am.', 75);
  }
  if (!answer.ok) stop(`Firebase refused (${answer.status}): ${(await answer.text()).slice(0, 300)}`);
  return answer.json();
}

async function count() {
  openAccount();
  let all = 0;
  const lines = [];
  for (const kind of kinds) {
    const [row] = await askFirebase('runAggregationQuery', {
      structuredAggregationQuery: {
        structuredQuery: { from: [{ collectionId: kind, allDescendants: true }] },
        aggregations: [{ alias: 'n', count: {} }],
      },
    });
    const n = Number(row.result.aggregateFields.n.integerValue);
    all += n;
    if (n) lines.push(`  ${kind.padEnd(16)} ${n}`);
  }
  say('In Firebase now:\n' + lines.join('\n'));
  say(`\nThat is ${all} records. Copying them uses ${all} of the 50000 free reads of today.`);
  if (all > 25000) {
    say('That is a lot. Do it late in the evening or before 9 am, so Ping keeps working for people.');
  }
}

async function downloadKind(kind, state) {
  let size = large.has(kind) ? 25 : 300, tries = 6;
  const root = `projects/${account.project_id}/databases/(default)/documents/`;
  while (!state[kind]?.isDone) {
    const at = state[kind] ?? { n: 0 };
    const asked = size;
    const rows = await askFirebase('runQuery', {
      structuredQuery: {
        from: [{ collectionId: kind, allDescendants: true }],
        orderBy: [{ field: { fieldPath: '__name__' }, direction: 'ASCENDING' }],
        ...(at.last ? {
          startAt: { values: [{ referenceValue: root + at.last }], before: false },
        } : {}),
        limit: size,
      },
    }, tries);
    if (rows.tooMuch) {
      size = Math.max(1, Math.floor(size / 3));
      process.stdout.write(`\r  ${kind.padEnd(16)} slower, ${size} at a time   `);
      await pause(process.env.TEST_GOOGLE ? 50 : (7 - tries) * 5000);
      tries--;
      continue;
    }
    tries = 6;
    const docs = rows.filter((r) => r.document).map((r) => ({
      p: r.document.name.slice(root.length), d: fields(r.document.fields),
    }));
    // If it stopped in the middle of writing, the end is thrown away.
    fs.truncateSync(file(kind + '.jsonl'), at.bytes ?? 0);
    fs.appendFileSync(file(kind + '.jsonl'), docs.map((d) => JSON.stringify(d) + '\n').join(''));
    state[kind] = {
      n: at.n + docs.length,
      last: docs.at(-1)?.p ?? at.last,
      bytes: fs.statSync(file(kind + '.jsonl')).size,
      isDone: docs.length < asked,
    };
    write('state.json', state);
    process.stdout.write(`\r  ${kind.padEnd(16)} ${state[kind].n}   `);
  }
  say(`\r  ${kind.padEnd(16)} ${state[kind].n}   `);
}

async function accounts() {
  const people = [];
  for (let next = ''; next !== undefined;) {
    const answer = await fetchAgain(
      `${google ?? 'https://identitytoolkit.googleapis.com'}/v1/projects/${account.project_id}` +
      `/accounts:batchGet?maxResults=500${next ? '&nextPageToken=' + encodeURIComponent(next) : ''}`,
      { headers: { authorization: `Bearer ${await token()}` } });
    if (!answer.ok) stop(`Firebase refused the accounts (${answer.status}): ${(await answer.text()).slice(0, 300)}`);
    const json = await answer.json();
    // Not the scrambled passwords. Nobody needs them.
    for (const u of json.users ?? []) {
      people.push({ uid: u.localId, email: u.email ?? '', isOff: u.disabled === true });
    }
    next = json.nextPageToken && json.users?.length ? json.nextPageToken : undefined;
  }
  return people;
}

async function download() {
  openAccount();
  if (process.argv.includes('--fresh')) fs.rmSync(here, { recursive: true, force: true });
  fs.mkdirSync(here, { recursive: true, mode: 0o700 });
  const { collectionIds: roots = [] } = await askFirebase('listCollectionIds', { pageSize: 100 });
  const unknown = roots.filter((r) => !kinds.includes(r) && !left.includes(r));
  if (unknown.length) say('Not part of Ping, so not copied: ' + unknown.join(', '));

  const people = await accounts();
  write('people.json', people);
  say('Copying from Firebase to this Mac:');
  say(`  ${'accounts'.padEnd(16)} ${people.length}`);
  const state = read('state.json', {});
  for (const kind of kinds) {
    if (!fs.existsSync(file(kind + '.jsonl'))) fs.writeFileSync(file(kind + '.jsonl'), '');
    await downloadKind(kind, state);
  }
  const bytes = kinds.reduce((sum, k) => sum + state[k].bytes, 0);
  say(`\nDone: ${kinds.reduce((sum, k) => sum + state[k].n, 0)} records, ${(bytes / 1e6).toFixed(1)} MB.`);
  if (bytes > 400e6) say('That is close to the 500 MB of the free plan of Supabase. Tell Claude before you go on.');
}

// ------------------------------------------------------------------ Supabase

const url = (process.env.SUPABASE_URL ?? '').replace(/\/$/, '');
const secret = process.env.SUPABASE_SECRET ?? '';

async function askSupabase(where, body, method = 'POST') {
  const answer = await fetchAgain(url + where, {
    method,
    headers: { apikey: secret, authorization: `Bearer ${secret}`, 'content-type': 'application/json' },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const text = await answer.text();
  const json = text ? JSON.parse(text) : null;
  if (!answer.ok) {
    const error = new Error(json?.message ?? json?.msg ?? text.slice(0, 200));
    error.status = answer.status;
    error.code = json?.error_code ?? json?.code;
    throw error;
  }
  return json;
}
const call = (name, args = {}) => askSupabase('/rest/v1/rpc/' + name, args);

async function peopleThere() {
  const found = new Map();
  for (let page = 1; ; page++) {
    const { users } = await askSupabase(`/auth/v1/admin/users?page=${page}&per_page=200`, undefined, 'GET');
    for (const u of users) found.set(u.app_metadata?.uid ?? u.id, u);
    if (users.length < 200) return found;
  }
}

async function* pieces() {
  let piece = [], size = 0;
  for (const kind of kinds) {
    if (!fs.existsSync(file(kind + '.jsonl'))) continue;
    const lines = readline.createInterface({ input: fs.createReadStream(file(kind + '.jsonl')) });
    for await (const line of lines) {
      if (!line) continue;
      if (piece.length && (size + line.length > 2e6 || piece.length >= 400)) {
        yield piece;
        piece = [];
        size = 0;
      }
      piece.push(JSON.parse(line));
      size += line.length;
    }
  }
  if (piece.length) yield piece;
}

function needsAll() {
  const state = read('state.json', {});
  if (process.argv.includes('--partly')) return;
  if (!kinds.every((k) => state[k]?.isDone)) stop('Run "download" first, until it says Done.');
}

async function upload() {
  needsAll();
  const people = read('people.json', []), there = await peopleThere();
  const problems = [];
  let n = 0;
  for (const p of people) {
    process.stdout.write(`\r  accounts ${++n} of ${people.length}   `);
    if (there.has(p.uid)) continue;
    if (!p.email) { problems.push(`${p.uid} has no email`); continue; }
    try {
      await askSupabase('/auth/v1/admin/users', {
        email: p.email, email_confirm: true, app_metadata: { uid: p.uid, old: true },
        ...(p.isOff ? { ban_duration: '876000h' } : {}),
      });
    } catch (error) {
      problems.push(`${p.email}: ${error.message}`);
    }
  }
  say();
  if (process.argv.includes('--fresh')) await call('move_clear');
  n = 0;
  for await (const piece of pieces()) {
    await call('move_in', { docs: piece, again: true });
    process.stdout.write(`\r  records ${n += piece.length}   `);
  }
  say(process.argv.includes('--partly')
    ? '\nWhat was copied so far is in Supabase, so you can test signing in.'
    : '\nEverything is in Supabase.');
  if (problems.length) say('These accounts need a look:\n  ' + problems.join('\n  '));
}

/** Before anybody is paused: do both keys work, and is every email free? */
async function ready() {
  openAccount();
  const people = await accounts(), there = await peopleThere();
  await call('move_count');
  const ours = new Set(people.map((p) => p.uid));
  const emails = new Set(people.map((p) => p.email.toLowerCase()));
  const clash = [...there].filter(([uid, u]) => !ours.has(uid) && emails.has(u.email?.toLowerCase()));
  if (clash.length) {
    stop('These test accounts in Supabase use the email of a real account. Delete them first in\n' +
      'Supabase, under Authentication, Users:\n  ' + clash.map(([, u]) => u.email).join('\n  '));
  }
  say(`Both keys work. ${people.length} accounts are ready to move.`);
}

async function check() {
  needsAll();
  const people = read('people.json', []), there = await peopleThere();
  const wrong = [];
  for (const p of people) {
    if (there.get(p.uid)?.email?.toLowerCase() !== p.email.toLowerCase()) wrong.push(`account ${p.email || p.uid}`);
  }
  let n = 0;
  for await (const piece of pieces()) {
    wrong.push(...await call('move_check', { docs: piece }));
    process.stdout.write(`\r  compared ${n += piece.length}   `);
  }
  const here = Object.values(await call('move_count')).reduce((a, b) => a + b, 0);
  if (here !== n) wrong.push(`Supabase has ${here} records, but this Mac has ${n}`);
  // Everybody in a chat must still be somebody.
  const known = new Set(people.map((p) => p.uid));
  let gone = 0, chats = 0;
  for (const line of fs.readFileSync(file('conversations.jsonl'), 'utf8').split('\n')) {
    if (!line) continue;
    chats++;
    const { d } = JSON.parse(line);
    if (d.members.some((m) => !known.has(m))) gone++;
  }
  say(`\n${people.length} accounts, ${chats} chats, ${n} records.`);
  if (gone) say(`${gone} chats have somebody who deleted their account. That was already so.`);
  if (wrong.length) {
    say(`\n${wrong.length} are NOT the same:\n  ` + wrong.slice(0, 40).join('\n  '));
    process.exit(1);
  }
  say('Everything is exactly the same in Supabase. Nothing is missing.');
}

const work = { ready, count, download, upload, check, finish: () => call('move_over') }[process.argv[2]];
if (!work) stop('Say what to do: count, download, upload, check or finish.');
if (!['count', 'download'].includes(process.argv[2]) && (!/^https?:\/\//.test(url) || !secret)) {
  stop('The address and secret key of Supabase are missing.');
}
try {
  await work();
} catch (error) {
  stop('It stopped: ' + error.message + '\nRun it again. If it keeps happening, send this line to Claude.');
}
