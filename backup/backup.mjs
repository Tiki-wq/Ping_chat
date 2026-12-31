// Saves all of Ping in one file, and reads it back to be sure it is complete.
import fs from 'node:fs';
import path from 'node:path';
import readline from 'node:readline';
import zlib from 'node:zlib';
import { once } from 'node:events';
import { finished } from 'node:stream/promises';
import { connect, tables } from './tables.mjs';

const folder = process.env.PING_FOLDER;
const project = 'qwhheepefsqezlwxsmbe';
const hosts = process.env.PING_HOST
  ? [process.env.PING_HOST]
  : ['aws-0', 'aws-1'].map((name) => `${name}-eu-central-1.pooler.supabase.com`);

let db;
for (const [i, host] of hosts.entries()) {
  try {
    db = await connect({
      host, port: Number(process.env.PING_PORT ?? 5432),
      user: process.env.PING_USER ?? `postgres.${project}`, password: process.env.PING_PASSWORD,
    });
    break;
  } catch (e) {
    if (/password authentication|SASL|28P01/i.test(`${e.message} ${e.code}`)) {
      console.error('That password is not right.');
      process.exit(3);
    }
    if (i < hosts.length - 1) continue;
    console.error(`Could not reach the database (${e.message}). Check your internet and try again.`);
    process.exit(1);
  }
}

// Everything as it was at one moment, and nothing can be changed by this.
await db.query('begin isolation level repeatable read read only');
const counts = {};
for (const name of Object.keys(tables)) {
  counts[name] = Number((await db.query(`select count(*) n from ${name}`)).rows[0].n);
}
const version = (await db.query('select last_value v from ping.versions')).rows[0].v;

fs.mkdirSync(folder, { recursive: true, mode: 0o700 });
const two = (n) => String(n).padStart(2, '0');
const d = new Date();
const name = `ping-${d.getFullYear()}-${two(d.getMonth() + 1)}-${two(d.getDate())}-${two(d.getHours())}${two(d.getMinutes())}.json.gz`;
const file = path.join(folder, name);
const half = `${file}.half`;
const gzip = zlib.createGzip();
const out = gzip.pipe(fs.createWriteStream(half, { mode: 0o600 }));
const put = async (value) => {
  if (!gzip.write(JSON.stringify(value) + '\n')) await once(gzip, 'drain');
};
await put({ ping: 1, at: d.toISOString(), version, counts });
for (const [table, order] of Object.entries(tables)) {
  await db.query(`declare rows no scroll cursor for select to_jsonb(t)::text r from ${table} t order by ${order}`);
  for (;;) {
    const { rows } = await db.query('fetch 100 from rows');
    if (rows.length === 0) break;
    // As text, because numbers can be larger than JavaScript can hold.
    for (const { r } of rows) await put({ t: table, r });
  }
  await db.query('close rows');
  console.log(`  ${table}: ${counts[table]}`);
}
gzip.end();
await finished(out);
await db.query('commit');
await db.end();

// Reads it back.
const found = Object.fromEntries(Object.keys(tables).map((t) => [t, 0]));
for await (const line of readline.createInterface({ input: fs.createReadStream(half).pipe(zlib.createGunzip()) })) {
  const row = JSON.parse(line);
  if (row.t) { JSON.parse(row.r); found[row.t]++; }
}
if (Object.keys(tables).some((t) => found[t] !== counts[t])) {
  fs.rmSync(half);
  console.error('The copy was not complete, so it was not kept. Please try again.');
  process.exit(1);
}
fs.renameSync(half, file);

// Three months of weekly copies.
const old = fs.readdirSync(folder).filter((f) => /^ping-\d{4}-\d\d-\d\d-\d{4}\.json\.gz$/.test(f)).sort().slice(0, -13);
for (const f of old) fs.rmSync(path.join(folder, f));
console.log(`Saved and checked: ${name} (${(fs.statSync(file).size / 1e6).toFixed(1)} MB)`);
