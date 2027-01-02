// Nobody can copy the list of people, and Ping can be closed for a while.
import { pg, as } from './pg.mjs';
let n = 0, bad = 0;
const ok = (what, good) => { n++; if (!good) { bad++; console.log('WRONG', what); } };
const put = (kind, path, data) => pg.query('insert into public.docs(kind,path,parent,id,data) values($1,$2,$3,$4,$5)',
  [kind, path, path.split('/').slice(0, -1).join('/'), path.split('/').at(-1), data]);
await pg.query(`insert into public.docs(kind,path,parent,id,data) select 'users','users/p'||i,'users','p'||i,
  jsonb_build_object('name','Person '||i,'username','person_'||i,'isPublic',true) from generate_series(1,1300) i`);
await put('usernames', 'usernames/person_1', { uid: 'p1' });
await put('admins', 'admins/p2', {});
await put('follows', 'follows/p3_p4', { from: 'p3', to: 'p4' });
const tell = (p) => p.then((r) => r[0].v ?? true, (e) => e.message);
const get = (who, paths) => tell(as(who, 'select public.db_get($1) v', [paths]));
const list = (who, q) => tell(as(who, 'select public.db_query($1::jsonb) v', [JSON.stringify(q)]));
const save = (who) => tell(as(who, 'select public.db_commit($1::jsonb) v', [JSON.stringify([{ op: 'set', p: `users/${who}/private/x`, d: { a: 1 } }])]));
const people = (from, to) => Array.from({ length: to - from }, (_, i) => `users/p${from + i}`);
const reads = async (who) => (await pg.query('select n from ping.counted where who=$1', ['me:' + who])).rows[0]?.n ?? 0;

ok('not the whole list', (await list('p1', { path: 'users' })).length === 120);
ok('nor by asking for more', (await list('p1', { path: 'users', limit: 2000 })).length === 120);
ok('suggestions work', (await list('p1', { path: 'users', from: 'p5', limit: 12 })).length === 12);
ok('counted', await reads('p1') === 252);
await get('p1', ['users/p1']); ok('you do not count', await reads('p1') === 252);
ok('looking up people', (await get('p1', people(10, 110))).length === 100 && await reads('p1') === 352);
const v = (await get('p1', ['users/p10']))[0].v;
await as('p1', 'select public.db_get($1, $2)', [['users/p10'], JSON.stringify({ 'users/p10': v })]);
ok('what the app already has is free', await reads('p1') === 353);
let got = 0, last;
for (let i = 0; i < 10; i++) { last = await get('p1', people(100 * i + 1, 100 * i + 101)); if (Array.isArray(last)) got++; }
ok('a scraper is stopped', /too-many/.test(last) && got === 6);
ok('others go on', Array.isArray(await get('p5', people(1, 50))));
ok('a stopped one still sees their own', (await get('p1', ['users/p1']))[0].d?.name === 'Person 1');
ok('and can still write', typeof await save('p1') === 'object');
await pg.query("update ping.counted set since = now() - interval '61 minutes' where who='me:p1'");
ok('works again in an hour', Array.isArray(await get('p1', people(1, 50))));
await pg.query("update ping.counted set in_day = 2990 where who='me:p1'");
ok('a day has a limit too', /too-many/.test(await get('p1', people(1, 50))));
await pg.query("update ping.counted set in_day = 9000, n = 9000 where who='me:p2'");
ok('admins are not stopped', Array.isArray(await get('p2', people(1, 100))));
ok('not who follows whom', /denied/.test(await list('p1', { path: 'follows' })));
ok('one person is fine', (await list('p1', { path: 'follows', where: [['to', '=', 'p4']] })).length === 1);

ok('a name when signing up', (await get('', ['usernames/person_1']))[0].d.uid === 'p1');
ok('not many at once', /denied/.test(await get('', Array.from({ length: 6 }, (_, i) => 'usernames/a' + i))));
const from = (heads, sql) => pg.transaction(async (t) => {
  await t.query("select set_config('request.jwt.claims','',true), set_config('request.headers',$1,true)", [JSON.stringify(heads)]);
  await t.exec('set local role anon');
  return (await t.query(sql)).rows;
});
const look = "select public.public_profile('person_7') v";
ok('the page of a profile', (await tell(from({ 'x-forwarded-for': '1.2.3.4, 9.9.9.9' }, look))).profile.username === 'person_7');
await pg.query('update ping.counted set n = 600 where who like $1', ['at:%']);
ok('one address is stopped', /too-many/.test(await tell(from({ 'x-forwarded-for': '1.2.3.4' }, look))));
ok('another goes on', typeof await tell(from({ 'x-forwarded-for': '1.2.3.5' }, look)) === 'object');
ok('the real address counts', typeof await tell(from({ 'x-forwarded-for': '1.2.3.4', 'cf-connecting-ip': '5.5.5.5' }, look)) === 'object');
ok('no address is kept', !/1\.2\.3|5\.5\.5/.test(JSON.stringify((await pg.query('select * from ping.counted')).rows)));

const join = async (ip, email) => (await pg.query('select public.before_sign_up($1) v',
  [JSON.stringify({ metadata: { ip_address: ip }, user: { email } })])).rows[0].v.error?.http_code ?? 'yes';
const all = []; for (let i = 0; i < 21; i++) all.push(await join('7.7.7.7', `a${i}@gmail.com`));
ok('twenty accounts', all.slice(0, 20).every((x) => x === 'yes') && all[20] === 429);
ok('others can join', await join('7.7.7.8', 'b@gmail.com') === 'yes');
ok('no throwaway email', await join('7.7.7.8', 'b@Mailinator.com') === 400);
const no = (who, sql) => as(who, sql).then(() => false, () => true);
for (const who of ['', 'p1']) {
  ok('closed tables ' + who, await no(who, 'select * from ping.counted') && await no(who, 'select * from ping.settings'));
  ok('closed functions ' + who, await no(who, "select public.before_sign_up('{}')") && await no(who, 'select ping.keep_reads(1)')
    && await no(who, "select ping.count_up('me:x',1,1,1)") && await no(who, 'select public.admin_set_updating(true)'));
}

const shut = async (who) => (await as(who, 'select public.is_updating() v'))[0].v;
ok('open', await shut('') === false);
await as('p2', 'select public.admin_set_updating(true)');
ok('everybody can tell', await shut('') === true && await shut('p5') === true);
for (const who of ['p5', '']) {
  ok('no reading ' + who, await get(who, ['usernames/person_1']) === 'updating');
  ok('no profile ' + who, await tell(as(who, look)) === 'updating');
}
ok('no lists or search', await list('p5', { path: 'users', limit: 5 }) === 'updating'
  && await tell(as('p5', "select public.search_people('person') v")) === 'updating');
ok('no saving', await save('p5') === 'updating'); ok('no new accounts', await join('7.7.7.9', 'c@gmail.com') === 503);
ok('admins go on', Array.isArray(await get('p2', ['users/p2'])) && typeof await save('p2') === 'object');
await as('p2', 'select public.admin_set_updating(false)');
ok('open again', Array.isArray(await get('p5', ['users/p5'])) && typeof await save('p5') === 'object');
console.log(`${n} checks, ${bad} wrong`);
process.exit(bad ? 1 : 0);
