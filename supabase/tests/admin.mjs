// Only the admin may use the admin page.
import { pg, as } from './pg.mjs';
let bad = 0, n = 0;
const ok = (what, good) => { n++; if (!good) { bad++; console.log('WRONG', what); } };
const fails = (work) => work.then(() => false, (e) => /denied/.test(e.message));
const t = (minutes) => ({ $t: (Date.now() - minutes * 60e3) * 1000 });
const put = (kind, path, data) => pg.query('insert into public.docs(kind,path,parent,id,data) values($1,$2,$3,$4,$5)',
  [kind, path, path.split('/').slice(0, -1).join('/'), path.split('/').at(-1), data]);
for (const [id, name] of [['boss', 'Boss'], ['a', 'Ann'], ['b', 'Ben']]) {
  await put('users', 'users/' + id, { name, username: id });
}
await put('admins', 'admins/boss', {});
await put('presence', 'presence/a', { open: true, at: t(1) });
await put('presence', 'presence/b', { open: true, at: t(600) });
await put('presence', 'presence/boss', { open: false, at: t(5000) });
await put('feedback', 'feedback/f1', { from: 'a', done: false });
await put('feedback', 'feedback/f2', { from: 'a', done: true });
await put('reports', 'reports/r1', { from: 'a', about: 'b', reason: 'Spam', messageText: 'buy this', at: t(50) });
await put('reports', 'reports/r2', { from: 'b', about: 'a', reason: 'Rude', messageText: '', at: t(5) });
await pg.query("insert into auth.users(id,email,raw_app_meta_data) values('n1','n1','{}'),('o1','o1','{\"uid\":\"x\"}')");
const view = async (who) => (await as(who, 'select public.admin_view() v'))[0].v;
const calls = [['select public.admin_view()', []], ['select public.admin_verify($1,true)', ['a']],
  ['select public.admin_report_done($1,true)', ['r1']]];
for (const [sql, args] of calls) {
  ok('others refused: ' + sql, await fails(as('a', sql, args)));
  ok('signed out refused: ' + sql, await fails(as('', sql, args)));
}
let v = await view('boss');
ok('counts', v.people === 3 && v.online === 1 && v.today === 2 && v.fresh === 1 && v.feedback === 1);
ok('reports, newest first', v.reports.map((r) => r.id).join() === 'r2,r1' && v.reports[1].text === 'buy this' && v.reports[1].done === false);
ok('nobody verified', v.verified.length === 0);
await as('boss', 'select public.admin_verify($1,true)', ['a']);
await as('boss', 'select public.admin_report_done($1,true)', ['r1']);
v = await view('boss');
ok('badge given', v.verified.join() === 'a');
ok('report done', v.reports[1].done === true && v.reports[1].reason === 'Spam');
await as('boss', 'select public.admin_verify($1,false)', ['a']);
ok('badge taken', (await view('boss')).verified.length === 0);
ok('name untouched', (await pg.query("select data->>'name' n from public.docs where path='users/a'")).rows[0].n === 'Ann');
ok('unknown person', await as('boss', 'select public.admin_verify($1,true)', ['nobody']).then(() => false, () => true));
console.log(`admin: ${n} checks, ${bad} wrong`);
process.exit(bad ? 1 : 0);
