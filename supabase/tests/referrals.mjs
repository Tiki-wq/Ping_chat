// Who may say they were invited, and who sees it.
import { pg } from './pg.mjs';
let bad = 0, n = 0;
const ok = (what, good) => { n++; if (!good) { bad++; console.log('WRONG', what); } };
const run = (sub, sql, args, meta = {}) => pg.transaction(async (t) => {
  await t.query("select set_config('request.jwt.claims',$1,true)", [sub ? JSON.stringify({ sub, app_metadata: meta }) : '']);
  await t.exec(`set local role ${sub ? 'authenticated' : 'anon'}`);
  return (await t.query(sql, args)).rows;
});
const fails = (work) => work.then(() => false, () => true);
const refer = async (sub, name, meta) => (await run(sub, 'select public.refer($1) r', [name], meta))[0].r;
const mine = async (sub, meta) => (await run(sub, 'select public.my_referrals() r', [], meta))[0].r;
for (const [id, name] of [['a', 'ann'], ['b', 'ben'], ['c', 'cat'], ['d', 'dan'], ['OLD', 'old'], ['late', 'late']]) {
  await pg.query('insert into auth.users(id,email,raw_app_meta_data,created_at) values($1,$2,$3,$4)',
    [id === 'OLD' ? 'new-old' : id, name + '@x', id === 'OLD' ? '{"uid":"OLD"}' : '{}',
      new Date(Date.now() - (id === 'late' ? 2 * 864e5 : 0))]);
  await pg.query("insert into public.docs(kind,path,parent,id,data) values('users','users/'||$1,'users',$1,$2),('usernames','usernames/'||$3::text,'usernames',$3,$4)",
    [id, { name, username: name }, name, { uid: id }]);
}
ok('first', await refer('b', 'ann'));
ok('capital letters', await refer('c', 'Ann'));
ok('only once', !(await refer('b', 'cat')));
ok('not yourself', !(await refer('d', 'dan')));
ok('nobody', !(await refer('d', 'nobody')));
ok('strange name', !(await refer('d', 'a/b/c')));
ok('old account', !(await refer('new-old', 'ann', { uid: 'OLD' })));
ok('too late', !(await refer('late', 'ann')));
ok('by somebody with an old id', await refer('d', 'old'));
ok('list', JSON.stringify((await mine('a')).sort()) === '["b","c"]');
ok('list with an old id', JSON.stringify(await mine('new-old', { uid: 'OLD' })) === '["d"]');
ok('others see nothing', (await mine('b')).length === 0);
ok('signed out', await fails(refer('', 'ann')) && await fails(mine('')));
ok('no reading', await fails(run('a', 'select * from ping.referrals')));
ok('no writing', await fails(run('a', "insert into ping.referrals values('d','a')")));
await pg.query("delete from public.docs where path='users/b'");
ok('deleted people are left out', JSON.stringify(await mine('a')) === '["c"]');
await run('b', 'select public.delete_my_account()');
ok('forgotten', (await pg.query("select 1 from ping.referrals where who='b'")).rows.length === 0);
ok('account gone', (await pg.query("select 1 from auth.users where id='b'")).rows.length === 0);
console.log(`${n} checks, ${bad} wrong`);
process.exit(bad ? 1 : 0);
