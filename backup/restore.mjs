// Puts a copy into an empty Supabase project. It refuses a project that has
// anything in it, so it can never overwrite the real Ping.
import fs from 'node:fs';
import readline from 'node:readline';
import zlib from 'node:zlib';
import { connect, tables } from './tables.mjs';

const file = process.argv[2];
// The address has [YOUR-PASSWORD] in it, which isn't needed here.
const url = new URL(process.env.PING_URL.replace(/:[^:@/]*@/, '@'));
const db = await connect({
  host: url.hostname, port: Number(url.port || 5432),
  user: decodeURIComponent(url.username), password: process.env.PING_PASSWORD,
});
const stop = async (text) => { console.error(text); await db.end(); process.exit(1); };
const one = async (sql, args) => Object.values((await db.query(sql, args)).rows[0])[0];

if (await one("select to_regclass('public.docs') is not null")) {
  await stop('This project already has Ping in it. Nothing was changed.');
}
if (Number(await one('select count(*) from auth.users')) > 0) {
  await stop('This project already has accounts in it. Nothing was changed.');
}
// All of it, or nothing.
await db.query('begin');
try {
  const folder = new URL('../supabase/migrations/', import.meta.url);
  for (const f of fs.readdirSync(folder).filter((f) => f.endsWith('.sql')).sort()) {
    await db.query(fs.readFileSync(new URL(f, folder), 'utf8'));
  }
  const columns = {};
  for (const table of Object.keys(tables)) {
    const [schema, name] = table.split('.');
    columns[table] = await one(`select string_agg(quote_ident(column_name), ', ' order by ordinal_position)
      from information_schema.columns where table_schema = $1 and table_name = $2 and is_generated = 'NEVER'`, [schema, name]);
  }
  const found = Object.fromEntries(Object.keys(tables).map((t) => [t, 0]));
  let head, table, rows = [], size = 0;
  const flush = async () => {
    if (rows.length === 0) return;
    await db.query(`insert into ${table} (${columns[table]}) select ${columns[table]}
      from unnest($1::jsonb[]) r, lateral jsonb_populate_record(null::${table}, r)`, [rows]);
    found[table] += rows.length;
    rows = []; size = 0;
  };
  for await (const line of readline.createInterface({ input: fs.createReadStream(file).pipe(zlib.createGunzip()) })) {
    const row = JSON.parse(line);
    if (row.ping) { head = row; continue; }
    if (!(row.t in tables)) throw new Error('This is not a copy of Ping.');
    if (row.t !== table || rows.length >= 200 || size > 4e6) await flush();
    table = row.t; rows.push(row.r); size += row.r.length;
  }
  await flush();
  if (!head) throw new Error('This is not a copy of Ping.');
  await db.query("select setval('ping.versions', $1)", [head.version]);
  for (const t of Object.keys(tables)) {
    const n = Number(await one(`select count(*) from ${t}`));
    if (n !== head.counts[t] || found[t] !== n) throw new Error(`${t}: ${n} instead of ${head.counts[t]}`);
    console.log(`  ${t}: ${n}`);
  }
  await db.query('commit');
  console.log(`Everything of ${head.at.slice(0, 10)} is back.`);
} catch (e) {
  await db.query('rollback').catch(() => {});
  await stop(`Stopped, and nothing was changed: ${e.message}`);
}
await db.end();
