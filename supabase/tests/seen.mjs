// You only hear which stories you watched yourself.
import { pg, as } from './pg.mjs';
let bad = 0;
const ok = (what, good) => { if (!good) { bad++; console.log('WRONG', what); } };
const at = (hours) => ({ name: 'x', at: { $t: (Date.now() - hours * 36e5) * 1000 } });
const saw = (who, story, hours) => pg.query(`insert into public.docs(kind,path,parent,id,data)
  values('story_views',$1,$2,$3,$4)`, [`users/o/stories/${story}/views/${who}`, `users/o/stories/${story}/views`, who, at(hours)]);
await saw('a', 's1', 1); await saw('a', 's2', 20); await saw('a', 'old', 90); await saw('b', 's3', 1);
const mine = async (who) => (await as(who, 'select public.my_seen_stories() r'))[0].r.sort().join();
ok('mine', await mine('a') === 's1,s2');
ok('others', await mine('b') === 's3');
ok('nobody', await mine('c') === '');
ok('signed out', await as('', 'select public.my_seen_stories()').then(() => false, () => true));
console.log(bad ? bad + ' wrong' : 'seen stories: all right');
process.exit(bad ? 1 : 0);
