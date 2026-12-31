// Word tiles: who may start and move.
import { pg, as } from './pg.mjs';
let n = 0, bad = 0;
const ok = (what, good) => { n++; if (!good) { bad++; console.log('WRONG', what); } };
const now = { $now: true };
for (const u of ['a', 'b', 'c']) await pg.query(`insert into public.docs(kind,path,parent,id,data) values('users','users/'||$1::text,'users',$1::text,'{}')`, [u]);
await pg.query(`insert into public.docs(kind,path,parent,id,data) values('conversations','conversations/a_b','conversations','a_b','{"members":["a","b"],"isGroup":false}')`);
const src = (await pg.query("select prosrc from pg_proc where proname='may_write'")).rows[0].prosrc;
ok('debate is gone', !src.includes('debate'));
const t = { $t: 1000 };
const may = async (who, op, o, x) => (await as(who, 'select 1').catch(() => 0), (await pg.transaction(async (q) => {
  await q.query("select set_config('request.jwt.claims',$1,true)", [JSON.stringify({ sub: 'x', app_metadata: { uid: who } })]);
  return (await q.query("select ping.may_write('games', $1, $2, $3, $4, $5) v", [['conversations', 'a_b', 'games', 'g'], op, o, x, t])).rows[0].v;
})) === true);
const g = (kind, more = {}) => ({ kind, startedBy: 'a', createdAt: t, players: ['a', 'b'], status: 'playing', turn: 'a', state: {}, scores: {}, winners: [], updatedAt: t, ...more });
for (const k of ['whot', 'ludo', 'trivia', 'song', 'charades', 'words']) ok('start ' + k, await may('a', 'create', null, g(k)));
ok('no debate', !(await may('a', 'create', null, g('debate'))));
ok('outsider', !(await may('c', 'create', null, g('words', { startedBy: 'c' }))));
ok('own turn', await may('a', 'update', g('words'), g('words', { turn: 'b' })));
ok('not your turn', !(await may('b', 'update', g('words'), g('words', { turn: 'b' }))));
ok('leaving', await may('b', 'update', g('words'), g('words', { players: ['a'] })));
console.log(`${n} checks, ${bad} wrong`);
process.exit(bad ? 1 : 0);
