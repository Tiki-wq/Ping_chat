// Public profiles and the pictures on them.
import { pg, as } from './pg.mjs';
let n = 0, bad = 0;
const ok = (what, good) => { n++; if (!good) { bad++; console.log('WRONG', what); } };
const put = (kind, path, data) => pg.query('insert into public.docs(kind,path,parent,id,data) values($1,$2,$3,$4,$5)',
  [kind, path, path.split('/').slice(0, -1).join('/'), path.split('/').at(-1), data]);
for (const [id, name] of [['a', 'Ada Okoye'], ['b', 'Bola Ade'], ['c', 'Chi'], ['x', 'Emeka']]) {
  await put('users', 'users/' + id, { name, username: 'user_' + id, bio: 'hi', birthday: '01-02', note: 'psst' });
}
await put('friends', 'users/a/friends/b', {}); await put('friends', 'users/b/friends/a', {});
await put('blocks', 'users/a/blocks/x', { name: 'Emeka' });
const save = (who, op, p, d) => as(who, 'select public.db_commit($1::jsonb) v', [JSON.stringify([{ op, p, d }])]).then(() => true, () => false);
const list = (who) => as(who, 'select public.db_query($1::jsonb) v', [JSON.stringify({ path: 'users/a/pictures', limit: 6 })])
  .then((r) => JSON.stringify(r[0].v).includes('YWJj'), () => false);
const page = async (who, name = 'user_a') => (await as(who, 'select public.public_profile($1) v', [name]))[0].v;
const found = async (who, text) => (await as(who, 'select public.search_people($1) v', [text]))[0].v.join();
const now = JSON.parse(process.env.NOW ?? '{"$now":true}');
const picture = { bytes: { $b: 'YWJj' }, at: now };

ok('add one', await save('a', 'set', 'users/a/pictures/0', picture));
ok('the last one', await save('a', 'set', 'users/a/pictures/5', picture));
ok('no seventh', !(await save('a', 'set', 'users/a/pictures/6', picture)));
ok('not for others', !(await save('b', 'set', 'users/a/pictures/1', picture)));
ok('nothing else in it', !(await save('a', 'set', 'users/a/pictures/1', { ...picture, more: 1 })));
ok('not too big', !(await save('a', 'set', 'users/a/pictures/1', { bytes: { $b: 'A'.repeat(300000) }, at: now })));
ok('you see yours', await list('a')); ok('friends see them', await list('b'));
ok('others do not', !(await list('c'))); ok('nor without account', !(await list('')));
ok('no page yet', await page('') === null);

ok('only you switch it', !(await save('b', 'update', 'users/a', { isPublic: true })));
ok('only yes or no', !(await save('a', 'update', 'users/a', { isPublic: 'maybe' })));
ok('switch it on', await save('a', 'update', 'users/a', { isPublic: true }));
const p = await page('');
ok('everybody sees the page', p.id === 'a' && p.profile.name === 'Ada Okoye' && p.pictures.length === 2);
ok('nothing private on it', !/01-02|psst|isPublic|friend/.test(JSON.stringify(p)));
ok('capital letters', (await page('', 'USER_A')).id === 'a');
ok('others see pictures now', await list('c')); ok('not somebody blocked', !(await list('x')));
ok('still not without account', !(await list('')));
ok('others stay private', await page('', 'user_b') === null && await page('', 'nobody') === null);
ok('no badge for yourself', !(await save('a', 'update', 'users/a', { verified: true })));
ok('switch it off', await save('a', 'update', 'users/a', { isPublic: false }) && await page('') === null && !(await list('c')));
ok('remove one', await save('a', 'delete', 'users/a/pictures/0') && !(await save('b', 'delete', 'users/a/pictures/5')));

ok('find by name', await found('c', 'ada') === 'a' && await found('c', 'okoy') === 'a' && await found('c', '@user_b') === 'b');
ok('start of a word', await found('c', 'ade') === 'b' && await found('c', 'koye') === '');
ok('not yourself', await found('a', 'ada') === '' && await found('a', '') === '' && await found('a', '%') === '');
ok('only with an account', await found('', 'ada').then(() => false, () => true));
console.log(`${n} checks, ${bad} wrong`);
process.exit(bad ? 1 : 0);
