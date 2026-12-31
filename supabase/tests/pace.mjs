// A flood is stopped, old passwords can't be guessed, and nobody else notices.
import { pg, as } from './pg.mjs';
let bad = 0, n = 0;
const ok = (what, good) => { n++; if (!good) { bad++; console.log('WRONG', what); } };
for (const id of ['a', 'b']) await pg.query(`insert into public.docs(kind,path,parent,id,data)
  values('users','users/'||$1::text,'users',$1::text,jsonb_build_object('name',$1::text,'username',$1::text))`, [id]);
const save = (who, n, text = 'x', once = null) => as(who, "select public.db_commit($1::jsonb, '{}', $2)", [JSON.stringify(
  Array.from({ length: n }, (_, i) => ({ op: 'set', p: `users/${who}/private/n${i}`, d: { text } }))), once])
  .then(() => 'yes', (e) => e.message);
const pace = async (who) => (await pg.query('select * from ping.pace where who=$1', [who])).rows[0];
ok('normal use', await save('a', 20) === 'yes' && (await pace('a')).changes === 20);
const once = '6f2b1f7e-0000-4000-8000-000000000001';
await save('a', 1, 'x', once); await save('a', 1, 'x', once);
ok('sent again counts once', (await pace('a')).changes === 21);
await pg.query("update ping.pace set changes = 1490 where who='a'");
ok('flood stopped', /too-many/.test(await save('a', 20)));
ok('others go on', await save('b', 20) === 'yes');
await pg.query("update ping.pace set since = now() - interval '6 minutes' where who='a'");
ok('works again after a while', await save('a', 20) === 'yes');
await pg.query("update ping.pace set bytes = 59990000 where who='a'");
ok('too much in one day', /too-many/.test(await save('a', 1, 'y'.repeat(30000))));
await pg.query("update ping.pace set today = current_date - 1 where who='a'");
ok('fine the next day', await save('a', 1, 'y'.repeat(30000)) === 'yes');
const no = (sql) => as('a', sql).then(() => false, () => true);
ok('nobody can reset it', await no('update ping.pace set changes=0'));
ok('nobody can call it', await no('select ping.keep_pace(1,1)'));
ok('nobody can look for old accounts', await no("select public.old_account('o@x')"));

await pg.query(`insert into auth.users(id,email,raw_app_meta_data) values('o','o@x','{"uid":"old1","old":true}')`);
const tried = async () => (await pg.query("select public.old_account('O@x') a")).rows[0].a;
for (let i = 0; i < 10; i++) ok('try ' + i, (await tried())?.uid === 'old1');
ok('eleventh try refused', await tried() === null);
await pg.query("update ping.tries set since = now() - interval '16 minutes'");
ok('can try again later', (await tried())?.uid === 'old1');
console.log(`${n} checks, ${bad} wrong`);
process.exit(bad ? 1 : 0);
