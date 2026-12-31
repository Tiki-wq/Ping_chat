// Nobody can give the blue badge to themselves or to somebody else.
import { pg, as } from './pg.mjs';
let bad = 0;
const ok = (what, good) => { if (!good) { bad++; console.log('WRONG', what); } };
await pg.query(`insert into public.docs(kind,path,parent,id,data) values
  ('users','users/a','users','a','{"name":"Ann","username":"ann"}'),
  ('users','users/v','users','v','{"name":"Vee","username":"vee","verified":true}')`);
const save = (uid, write) => as(uid, 'select public.db_commit($1::jsonb) r', [JSON.stringify([write])]).then(() => true, () => false);
const now = async (id) => (await pg.query('select data from public.docs where path=$1', ['users/' + id])).rows[0].data;
ok('own name still works', await save('a', { op: 'update', p: 'users/a', d: { name: 'Anna' } }));
ok('it was saved', (await now('a')).name === 'Anna');
await save('a', { op: 'update', p: 'users/a', d: { verified: true } });
await save('a', { op: 'update', p: 'users/a', d: { name: 'X', verified: true } });
await save('a', { op: 'set', p: 'users/a', d: { name: 'X', username: 'ann', verified: true } });
await save('v', { op: 'update', p: 'users/a', d: { verified: true } });
ok('no badge', !('verified' in await now('a')));
ok('a verified person can edit', await save('v', { op: 'update', p: 'users/v', d: { name: 'Vera' } }));
ok('and keeps it', (await now('v')).verified === true && (await now('v')).name === 'Vera');
console.log(bad ? bad + ' wrong' : 'badge: all right');
process.exit(bad ? 1 : 0);
