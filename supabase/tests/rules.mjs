// Runs the same checks as before, but against the Supabase database.
import {pg,as} from './pg.mjs';
export class By{constructor(n){this.n=n}} export class Ts{constructor(v){this.v=v}}
export const later=h=>new Ts(Date.now()+h*36e5);
const enc=x=>x==='NOW'?{$now:1}:x===undefined?{$del:1}:x instanceof Ts?{$t:Math.round(x.v*1000)}:x instanceof By?{$b:'A'.repeat(Math.ceil(x.n*4/3))}:x instanceof Date?{$t:x*1000}:Array.isArray(x)?x.map(enc):x&&typeof x==='object'?Object.fromEntries(Object.entries(x).map(([k,v])=>[k,enc(v)])):x;
const fix=(p,d)=>d&&d.bytes==='x'?{bytes:new By(3)}:d;
export const errs=[];
export async function run(uid,ops){
 try{
  const W=[];for(const[op,p,d]of ops){
   if(op==='get'){const r=(await as(uid,'select public.db_get(array[$1]) r',[p]))[0].r;if(r[0].e)return r[0].e;continue;}
   if(op==='list'){const c=p.split('/').slice(0,-1).join('/');const r=(await as(uid,'select public.db_query($1) r',[JSON.stringify({path:c})]))[0].r;if(!r.some(x=>x.p===p))return 'not listed';continue;}
   W.push(op==='delete'?{op,p}:{op,p,d:op==='set'?Object.fromEntries(Object.entries(enc(fix(p,d))).filter(([,v])=>!v||!v.$del)):enc(d)});}
  if(W.length)await as(uid,'select public.db_commit($1) r',[JSON.stringify(W)]);
  return 'ok';
 }catch(e){return e.message+' '+(e.detail??'')+(/permission|abort|not-found|unauth|invalid/.test(e.message)?'':' !!'+(e.where??'').slice(0,300))}
}
const strip=p=>p.replace('/databases/(default)/documents/','');
// Lets a check change what is saved, without the rules.
export const poke=async(p,f,v)=>pg.query('update public.docs set data=data||jsonb_build_object($2::text,$3::jsonb) where path=$1',[strip(p),f,JSON.stringify(enc(v))]);
export const raw=async p=>(await pg.query('select data from public.docs where path=$1',[strip(p)])).rows[0]?.data;
export const plant=async(kind,p,d)=>pg.query('insert into public.docs(kind,path,parent,id,data) values($1,$2,$3,$4,$5)',[kind,p,p.split('/').slice(0,-1).join('/'),p.split('/').pop(),JSON.stringify(enc(d))]);
