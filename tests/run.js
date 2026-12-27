// Skenario: PostgreSQL (PGlite) + halaman asli di jsdom dengan klien Supabase tiruan.
const fs=require('fs'),path=require('path'),{PGlite}=require('@electric-sql/pglite'),{JSDOM,VirtualConsole}=require('jsdom');
const root=path.join(__dirname,'..'),read=f=>fs.readFileSync(path.join(root,f),'utf8'),sleep=ms=>new Promise(r=>setTimeout(r,ms));
let fails=0;const check=(name,ok,info='')=>{if(!ok)fails++;console.log((ok?'ok    ':'GAGAL ')+name+(ok?'':' '+info))};
(async()=>{const pg=new PGlite();
await pg.exec(`create role anon;create role authenticated;create schema auth;create table auth.users(id uuid primary key default gen_random_uuid(),email text);
create function auth.uid() returns uuid language sql as $$select nullif(current_setting('app.uid',true),'')::uuid$$;
create schema storage;create table storage.buckets(id text primary key,name text,public boolean,file_size_limit int,allowed_mime_types text[]);create table storage.objects(bucket_id text);alter table storage.objects enable row level security;
grant usage on schema public,auth to authenticated;alter default privileges in schema public grant all on tables to authenticated;`);
for(const f of ['schema.sql','seed.sql']){try{await pg.exec(read('supabase/'+f));check('SQL '+f,true)}catch(e){check('SQL '+f,false,e.message);process.exit(1)}}
const add=async n=>(await pg.query('insert into auth.users(email) values($1) returning id',[n+'@x'])).rows[0].id;
const adm=await add('bos'),usr=await add('siswa');await pg.query("update profiles set role='admin' where id=$1",[adm]);
let queue=Promise.resolve();
const as=(uid,sql,args=[])=>{const r=queue.then(async()=>{await pg.exec(`set app.uid='${uid}';set role authenticated`);try{return(await pg.query(sql,args)).rows}finally{await pg.exec('reset role')}});queue=r.catch(()=>{});return r};
const rpc=async(uid,n,a={})=>{const k=Object.keys(a),call=`${n}(${k.map((x,i)=>`${x}:=$${i+1}`)})`,set=['my_sessions','admin_posts'].includes(n),
 rows=await as(uid,set?`select * from ${call}`:`select ${call} as v`,k.map(x=>a[x]&&typeof a[x]=='object'?JSON.stringify(a[x]):a[x]));return set?rows:rows[0].v};
const test=async(name,fn)=>{try{check(name,await fn()!==false)}catch(e){check(name,false,e.message)}};
const denied=fn=>fn().then(r=>Array.isArray(r)&&!r.length,()=>true);
let sid,tid,ts;
await test('latihan campuran dan nilai',async()=>{sid=await rpc(usr,'start_session',{p_sub:'campuran',p_diff:'campuran',p_count:6,p_minutes:10});let d=await rpc(usr,'get_session',{p_id:sid});if(d.items.some(q=>q.e||q.o.some(o=>'s'in o)))return false;
 await rpc(usr,'save_answer',{p_id:sid,p_no:1,p_key:d.items[0].o[0].k,p_flag:false});await rpc(usr,'submit_session',{p_id:sid});d=await rpc(usr,'get_session',{p_id:sid});return d.done&&d.max==30});
await test('user tidak bisa baca kunci',()=>denied(()=>as(usr,'select * from question_options')));
await test('user tidak bisa ubah role',async()=>{await as(usr,"update profiles set role='admin'").catch(()=>{});return(await as(usr,'select role from profiles'))[0].role=='user'});
await test('user ditolak di fungsi admin',()=>denied(()=>rpc(usr,'admin_overview')));
await test('import JSON tidak valid ditolak utuh',async()=>{const r=await rpc(adm,'import_questions',{p:{version:1,questions:[{subtest:'X'}]},p_commit:true});return !r.saved&&r.errors.length==1});
const t0=new Date(Date.now()-6e4).toISOString(),t1=new Date(Date.now()+36e5).toISOString(),p={title:'TO',start:t0,end:t1,min:10,n:{TWK:1,TIU:1,TKP:1},pg:{TWK:5}};
await test('draft lalu terbit tryout',async()=>{tid=await rpc(adm,'save_tryout',{p,p_publish:false});await rpc(adm,'save_tryout',{p:{...p,id:tid},p_publish:true});ts=await rpc(usr,'join_tryout',{p_id:tid});return !!ts});
await test('hasil tryout terkunci',async()=>{await rpc(usr,'submit_session',{p_id:ts});return(await rpc(usr,'get_session',{p_id:ts})).hidden});
await test('hasil admin + kelulusan',async()=>(await rpc(adm,'tryout_results'))[0].lulus=='tidak');
await test('statistik, riwayat, bookmark, peringkat, analitik',async()=>{await rpc(usr,'my_stats',{p_days:7});await rpc(usr,'my_history',{p_from:'2000-01-01',p_to:'2100-01-01'});await rpc(usr,'toggle_bookmark',{p_id:sid,p_no:1});await rpc(usr,'ranking',{p_tryout:tid});await rpc(adm,'question_stats');await rpc(usr,'save_profile',{p_name:'Sis',p_rank:true})});
await test('konten publish',async()=>{await rpc(adm,'save_post',{p_id:null,p_kind:'konten',p_blocks:[{t:'judul',text:'Halo'}],p_sort:0,p_active:true,p_publish:true});return(await rpc(usr,'home_content')).length==1});
const pages={'':[usr,['dashboard','latihan','statistik','peringkat','profil','ujian?id='+sid]],'admin/':[adm,['index','users','soal','edit','import','tryout','hasil','konten','analitik']]};
for(const[dir,[uid,list]]of Object.entries(pages))for(const item of list){const[name,q]=item.split('?'),file=dir+name+'.html',errs=[];
 const vc=new VirtualConsole();vc.on('jsdomError',e=>{if(!/navigation/.test(e.message))errs.push(e.detail?.message||e.message)});
 const dom=new JSDOM(read(file).replace(/<script[^>]*><\/script>/g,''),{url:'http://t/'+file+(q?'?'+q:''),runScripts:'outside-only',virtualConsole:vc}),w=dom.window;
 w.KQ_CONFIG={EMAIL_DOMAIN:'x'};w.alert=m=>errs.push(m);
 w.supabase={createClient:()=>({auth:{getSession:async()=>({data:{session:{user:{id:uid}}}})},rpc:(n,a)=>rpc(uid,n,a).then(data=>({data}),error=>({error})),from:()=>({select:()=>({eq:()=>({single:async()=>({data:(await as(uid,'select * from profiles where id=$1',[uid]))[0]})})})})})};
 for(const m of read(file).matchAll(/src="([^"]+\.js)"/g))if(!/^http|config\.js/.test(m[1]))w.eval(read(path.join(dir,m[1])));
 await sleep(400);const h=w.document.getElementById('app').innerHTML;
 check('halaman '+file,!errs.length&&h.includes('<main')&&!h.includes('Gagal memuat'),errs.join(';')||h.slice(0,200));w.close()}
console.log(fails?fails+' GAGAL':'SEMUA LOLOS');process.exit(fails?1:0)})();
