create table profiles(id uuid primary key references auth.users on delete cascade, username text unique not null, role text not null default 'user' check(role in('user','admin')), active boolean not null default true, created_at timestamptz default now());
create table questions(id bigint generated always as identity primary key, subtest text not null check(subtest in('TWK','TIU','TKP')), difficulty text not null check(difficulty in('mudah','sedang','sulit')), topic text not null, body text not null, explanation text not null, archived boolean default false);
create table question_options(id bigint generated always as identity primary key, question_id bigint not null references questions on delete cascade, body text not null, score int not null check(score between 0 and 5));
create table practice_sessions(id uuid primary key default gen_random_uuid(), user_id uuid not null references profiles on delete cascade, created_at timestamptz default now(), ends_at timestamptz, submitted_at timestamptz, score int, max_score int);
create table session_questions(session_id uuid references practice_sessions on delete cascade, no int, question_id bigint references questions, snapshot jsonb not null, answer text, flagged boolean default false, primary key(session_id,no));
create index on practice_sessions(user_id,created_at desc);
-- Tanpa policy = tidak bisa diakses langsung; semua lewat fungsi di bawah.
alter table profiles enable row level security;
alter table questions enable row level security;
alter table question_options enable row level security;
alter table practice_sessions enable row level security;
alter table session_questions enable row level security;
create policy own_profile on profiles for select using(id=auth.uid());

create function new_user() returns trigger language plpgsql security definer set search_path=public as $$
begin insert into profiles(id,username) values(new.id,lower(split_part(new.email,'@',1))); return new; end $$;
create trigger on_new_user after insert on auth.users for each row execute function new_user();

create function me() returns uuid language plpgsql stable security definer set search_path=public as $$
begin if not exists(select 1 from profiles where id=auth.uid() and active) then raise exception 'Akses ditolak'; end if; return auth.uid(); end $$;

create function stock(p_sub text,p_diff text) returns int language sql security definer set search_path=public as $$
select count(*)::int from questions where me() is not null and not archived and (p_sub='campuran' or subtest=p_sub) and (p_diff='campuran' or difficulty=p_diff) $$;

create function start_session(p_sub text,p_diff text,p_count int,p_minutes int) returns uuid language plpgsql security definer set search_path=public as $$
declare uid uuid:=me(); sid uuid;
begin
 if p_count is null or p_count<1 or p_count>stock(p_sub,p_diff) then raise exception 'Jumlah soal melebihi stok'; end if;
 if p_minutes<0 or p_minutes>300 then raise exception 'Durasi tidak valid'; end if;
 insert into practice_sessions(user_id,ends_at) values(uid, case when p_minutes>0 then now()+make_interval(mins=>p_minutes) end) returning id into sid;
 insert into session_questions(session_id,no,question_id,snapshot)
 select sid,row_number() over(order by r,random()),id,
  jsonb_build_object('sub',subtest,'q',body,'e',explanation,'o',(select jsonb_agg(jsonb_build_object('k',gen_random_uuid(),'t',o.body,'s',o.score) order by random()) from question_options o where o.question_id=x.id))
 from (select *,row_number() over(partition by subtest order by random()) r from questions where not archived and (p_sub='campuran' or subtest=p_sub) and (p_diff='campuran' or difficulty=p_diff)) x
 order by r,random() limit p_count;
 return sid;
end $$;

create function submit_session(p_id uuid) returns void language plpgsql security definer set search_path=public as $$
begin
 update practice_sessions p set submitted_at=least(now(),coalesce(ends_at,now())),
  score=(select coalesce(sum((o->>'s')::int),0) from session_questions s, jsonb_array_elements(s.snapshot->'o') o where s.session_id=p.id and o->>'k'=s.answer),
  max_score=(select count(*)*5 from session_questions where session_id=p.id)
 where id=p_id and user_id=me() and submitted_at is null;
end $$;

create function save_answer(p_id uuid,p_no int,p_key text,p_flag boolean) returns void language plpgsql security definer set search_path=public as $$
begin
 perform 1 from practice_sessions where id=p_id and user_id=me() and submitted_at is null and (ends_at is null or now()<ends_at) for update;
 if not found then raise exception 'Sesi sudah berakhir'; end if;
 update session_questions set answer=p_key,flagged=p_flag where session_id=p_id and no=p_no and (p_key is null or snapshot->'o' @> jsonb_build_array(jsonb_build_object('k',p_key)));
 if not found then raise exception 'Jawaban tidak valid'; end if;
end $$;

create function get_session(p_id uuid) returns jsonb language plpgsql security definer set search_path=public as $$
declare s practice_sessions;
begin
 select * into s from practice_sessions where id=p_id and user_id=me();
 if not found then raise exception 'Sesi tidak ditemukan'; end if;
 if s.submitted_at is null and s.ends_at<=now() then perform submit_session(p_id); select * into s from practice_sessions where id=p_id; end if;
 return jsonb_build_object('id',s.id,'done',s.submitted_at is not null,'score',s.score,'max',s.max_score,'left',extract(epoch from s.ends_at-now())::int,
 'items',(select jsonb_agg(jsonb_build_object('no',no,'sub',snapshot->'sub','q',snapshot->'q','answer',answer,'flag',flagged,
   'e',case when s.submitted_at is not null then snapshot->'e' end,
   'o',(select jsonb_agg(case when s.submitted_at is null then o-'s' else o end order by i) from jsonb_array_elements(snapshot->'o') with ordinality a(o,i))) order by no) from session_questions where session_id=p_id));
end $$;

create function my_sessions() returns setof practice_sessions language sql security definer set search_path=public as $$
select * from practice_sessions where user_id=me() order by created_at desc limit 50 $$;
create table audit_logs(id bigint generated always as identity primary key, actor uuid, action text, detail text, at timestamptz default now());
create table tryouts(id uuid primary key default gen_random_uuid(), title text not null, starts_at timestamptz not null, ends_at timestamptz not null check(ends_at>starts_at), minutes int not null check(minutes between 1 and 300), published boolean default false);
create table tryout_questions(tryout_id uuid references tryouts on delete cascade, question_id bigint references questions, snapshot jsonb not null, primary key(tryout_id,question_id));
alter table practice_sessions add tryout_id uuid references tryouts, add unique(user_id,tryout_id);
alter table audit_logs enable row level security; alter table tryouts enable row level security; alter table tryout_questions enable row level security;

create function admin() returns uuid language plpgsql stable security definer set search_path=public as $$
begin if not exists(select 1 from profiles where id=auth.uid() and active and role='admin') then raise exception 'Khusus admin'; end if; return auth.uid(); end $$;

create function check_q(q jsonb) returns text language plpgsql immutable as $$
declare o jsonb:=q->'options';
begin
 if coalesce(q->>'subtest','') not in('TWK','TIU','TKP') then return 'subtest tidak valid'; end if;
 if coalesce(q->>'difficulty','') not in('mudah','sedang','sulit') then return 'difficulty tidak valid'; end if;
 if coalesce(trim(q->>'topic'),'')='' or coalesce(trim(q->>'question'),'')='' or coalesce(trim(q->>'explanation'),'')='' then return 'topic, question, explanation wajib diisi'; end if;
 if jsonb_typeof(o) is distinct from 'array' then return 'options harus array'; end if;
 if (select string_agg(x->>'id','' order by x->>'id') from jsonb_array_elements(o) x) is distinct from 'ABCDE' then return 'opsi harus A-E unik'; end if;
 if exists(select 1 from jsonb_array_elements(o) x where coalesce(trim(x->>'text'),'')='' or coalesce(x->>'score','') !~ '^[0-5]$') then return 'teks atau skor opsi tidak valid'; end if;
 if (select count(distinct trim(x->>'text')) from jsonb_array_elements(o) x)<5 then return 'teks opsi tidak boleh sama'; end if;
 if q->>'subtest'='TKP' then
  if q->>'correctOption' is not null or exists(select 1 from jsonb_array_elements(o) x where x->>'score'='0') then return 'TKP: skor 1-5 dan correctOption null'; end if;
 elsif (select count(*) from jsonb_array_elements(o) x where x->>'score'='5')<>1 or (select count(*) from jsonb_array_elements(o) x where x->>'score'='0')<>4
   or not o @> jsonb_build_array(jsonb_build_object('id',q->>'correctOption','score',5)) then return 'TWK/TIU: satu skor 5 sesuai correctOption, lainnya 0'; end if;
 return null;
end $$;

create function put_q(q jsonb,p_id bigint) returns void language plpgsql security definer set search_path=public as $$
declare qid bigint:=p_id;
begin
 if qid is null then insert into questions(subtest,difficulty,topic,body,explanation) values(q->>'subtest',q->>'difficulty',trim(q->>'topic'),trim(q->>'question'),trim(q->>'explanation')) returning id into qid;
 else update questions set subtest=q->>'subtest',difficulty=q->>'difficulty',topic=trim(q->>'topic'),body=trim(q->>'question'),explanation=trim(q->>'explanation') where id=qid; delete from question_options where question_id=qid; end if;
 insert into question_options(question_id,body,score) select qid,trim(x->>'text'),(x->>'score')::int from jsonb_array_elements(q->'options') x order by x->>'id';
end $$;

-- Semua atau tidak sama sekali. p_commit=false untuk pratinjau.
create function import_questions(p jsonb,p_commit boolean,p_id bigint default null) returns jsonb language plpgsql security definer set search_path=public as $$
declare uid uuid:=admin(); q jsonb; i int:=0; err text; errs jsonb:='[]'; seen text[]:='{}'; b text;
begin
 if p->>'version' is distinct from '1' or jsonb_typeof(p->'questions') is distinct from 'array' then raise exception 'Format harus {"version":1,"questions":[...]}'; end if;
 if jsonb_array_length(p->'questions') not between 1 and 500 then raise exception 'Jumlah soal harus 1-500'; end if;
 for q in select * from jsonb_array_elements(p->'questions') loop
  i:=i+1; b:=lower(trim(q->>'question')); err:=check_q(q);
  if err is null and (b=any(seen) or exists(select 1 from questions where lower(body)=b and id is distinct from p_id)) then err:='soal duplikat'; end if;
  seen:=seen||b; if err is not null then errs:=errs||jsonb_build_object('no',i,'error',err); end if;
 end loop;
 if p_commit and errs='[]' then
  for q in select * from jsonb_array_elements(p->'questions') loop perform put_q(q,p_id); end loop;
  insert into audit_logs(actor,action,detail) values(uid,'simpan_soal',i||' soal');
 end if;
 return jsonb_build_object('total',i,'errors',errs,'saved',p_commit and errs='[]');
end $$;

create function admin_questions(p_search text) returns jsonb language plpgsql security definer set search_path=public as $$
begin perform admin(); return coalesce((select jsonb_agg(jsonb_build_object('id',id,'archived',archived,'subtest',subtest,'difficulty',difficulty,'topic',topic,'question',body,'explanation',explanation,
 'correctOption',case when subtest<>'TKP' then (select chr(64+n::int) from (select score,row_number() over(order by id) n from question_options where question_id=q.id) z where score=5) end,
 'options',(select jsonb_agg(jsonb_build_object('id',chr(64+n::int),'text',body,'score',score) order by n) from (select *,row_number() over(order by id) n from question_options where question_id=q.id) z)) order by id desc)
 from questions q where body ilike '%'||p_search||'%' or topic ilike '%'||p_search||'%'),'[]'); end $$;

create function archive_question(p_id bigint,p_on boolean) returns void language plpgsql security definer set search_path=public as $$
begin insert into audit_logs(actor,action,detail) values(admin(),case when p_on then 'arsip' else 'pulihkan' end,p_id::text); update questions set archived=p_on where id=p_id; end $$;

create function publish_tryout(p_title text,p_start timestamptz,p_end timestamptz,p_min int,p_twk int,p_tiu int,p_tkp int) returns void language plpgsql security definer set search_path=public as $$
declare uid uuid:=admin(); tid uuid; r record; n int;
begin
 if coalesce(trim(p_title),'')='' or least(p_twk,p_tiu,p_tkp)<0 or p_twk+p_tiu+p_tkp<1 or p_end<=now() then raise exception 'Data tryout tidak valid'; end if;
 insert into tryouts(title,starts_at,ends_at,minutes,published) values(p_title,p_start,p_end,p_min,true) returning id into tid;
 for r in select * from (values('TWK',p_twk),('TIU',p_tiu),('TKP',p_tkp)) v(s,c) loop
  insert into tryout_questions select tid,q.id,jsonb_build_object('sub',q.subtest,'q',q.body,'e',q.explanation,'o',(select jsonb_agg(jsonb_build_object('t',body,'s',score)) from question_options where question_id=q.id))
  from questions q where subtest=r.s and not archived order by random() limit r.c;
  get diagnostics n=row_count; if n<r.c then raise exception 'Stok % tidak cukup',r.s; end if;
 end loop;
 insert into audit_logs(actor,action,detail) values(uid,'terbit_tryout',p_title);
end $$;

create function list_tryouts() returns jsonb language sql security definer set search_path=public as $$
select coalesce(jsonb_agg(to_jsonb(t)||jsonb_build_object('session',s.id,'done',s.submitted_at is not null or s.ends_at<=now(),'open',now() between t.starts_at and t.ends_at) order by t.starts_at desc),'[]')
from tryouts t left join practice_sessions s on s.tryout_id=t.id and s.user_id=me() where t.published and me() is not null $$;

create function join_tryout(p_id uuid) returns uuid language plpgsql security definer set search_path=public as $$
declare uid uuid:=me(); t tryouts; sid uuid;
begin
 select id into sid from practice_sessions where user_id=uid and tryout_id=p_id; if found then return sid; end if;
 select * into t from tryouts where id=p_id and published and now()>=starts_at and now()<ends_at; if not found then raise exception 'Tryout tidak sedang dibuka'; end if;
 insert into practice_sessions(user_id,tryout_id,ends_at) values(uid,p_id,least(t.ends_at,now()+make_interval(mins=>t.minutes))) returning id into sid;
 insert into session_questions(session_id,no,question_id,snapshot)
 select sid,row_number() over(order by snapshot->>'sub' desc,random()),question_id,
  snapshot||jsonb_build_object('o',(select jsonb_agg(o||jsonb_build_object('k',gen_random_uuid()) order by random()) from jsonb_array_elements(snapshot->'o') o))
 from tryout_questions where tryout_id=p_id;
 return sid;
end $$;

create function finalize(p_id uuid) returns void language sql security definer set search_path=public as $$
update practice_sessions p set submitted_at=least(now(),coalesce(ends_at,now())),
 score=(select coalesce(sum((o->>'s')::int),0) from session_questions s, jsonb_array_elements(s.snapshot->'o') o where s.session_id=p.id and o->>'k'=s.answer),
 max_score=(select count(*)*5 from session_questions where session_id=p.id)
where id=p_id and submitted_at is null $$;

create function locked(p_tryout uuid) returns boolean language sql stable security definer set search_path=public as $$
select exists(select 1 from tryouts where id=p_tryout and now()<ends_at) $$;

alter function get_session(uuid) rename to get_session_raw;
create function get_session(p_id uuid) returns jsonb language plpgsql security definer set search_path=public as $$
declare r jsonb:=get_session_raw(p_id);
begin
 if (r->>'done')::boolean and locked((select tryout_id from practice_sessions where id=p_id)) then return '{"done":true,"hidden":true}'; end if;
 return r;
end $$;

create or replace function my_sessions() returns setof practice_sessions language plpgsql security definer set search_path=public as $$
declare r practice_sessions;
begin
 for r in select * from practice_sessions where user_id=me() order by created_at desc limit 50 loop
  if locked(r.tryout_id) then r.score:=null; r.max_score:=null; end if; return next r;
 end loop;
end $$;

create function tryout_results() returns jsonb language plpgsql security definer set search_path=public as $$
begin
 perform admin(); perform finalize(id) from practice_sessions where tryout_id is not null and ends_at<=now();
 return coalesce((select jsonb_agg(x order by x.tryout,x.skor desc nulls last) from (select t.title tryout,p.username,s.score skor,
  (select sum((o->>'s')::int) from session_questions q,jsonb_array_elements(q.snapshot->'o') o where q.session_id=s.id and q.snapshot->>'sub'='TWK' and o->>'k'=q.answer) twk,
  (select sum((o->>'s')::int) from session_questions q,jsonb_array_elements(q.snapshot->'o') o where q.session_id=s.id and q.snapshot->>'sub'='TIU' and o->>'k'=q.answer) tiu,
  (select sum((o->>'s')::int) from session_questions q,jsonb_array_elements(q.snapshot->'o') o where q.session_id=s.id and q.snapshot->>'sub'='TKP' and o->>'k'=q.answer) tkp,
  round(extract(epoch from s.submitted_at-s.created_at)/60,1) menit, case when s.submitted_at is null then 'berlangsung' else 'selesai' end status
  from practice_sessions s join profiles p on p.id=s.user_id join tryouts t on t.id=s.tryout_id) x),'[]');
end $$;

revoke execute on function put_q(jsonb,bigint), finalize(uuid), get_session_raw(uuid) from public,anon,authenticated;
create or replace function admin_overview() returns jsonb language plpgsql security definer set search_path=public as $$
begin perform admin(); return jsonb_build_object(
 'users',coalesce((select jsonb_agg(to_jsonb(x) order by x.username) from (select p.*,max(s.created_at) as last,count(s.submitted_at) as done from profiles p left join practice_sessions s on s.user_id=p.id group by p.id) x),'[]'),
 'sessions',(select count(*) from practice_sessions),'tryouts',(select count(*) from tryouts),
 'questions',coalesce((select jsonb_agg(to_jsonb(y)) from (select subtest,difficulty,count(*) n from questions where not archived group by 1,2 order by 1,2) y),'[]'),
 'audit',coalesce((select jsonb_agg(to_jsonb(z)) from (select a.at,a.action,a.detail,p.username from audit_logs a left join profiles p on p.id=a.actor order by a.id desc limit 50) z),'[]'));
end $$;
create or replace function admin_user_days(p_id uuid) returns jsonb language plpgsql security definer set search_path=public as $$
begin perform admin(); return coalesce((select jsonb_agg(to_jsonb(x) order by x.tanggal desc) from (select (submitted_at at time zone 'Asia/Jakarta')::date tanggal,count(*) sesi,sum(score) poin,sum(max_score) maks from practice_sessions where user_id=p_id and submitted_at is not null group by 1) x),'[]'); end $$;
alter table profiles add column if not exists display_name text check(length(display_name)<=40), add column if not exists show_in_rank boolean not null default false;

create or replace function save_profile(p_name text,p_rank boolean) returns void language sql security definer set search_path=public as $$
update profiles set display_name=nullif(trim(p_name),''),show_in_rank=p_rank where id=me() $$;

-- Tryout yang jadwalnya belum berakhir tidak dihitung agar nilai tidak bocor.
create or replace function my_stats(p_days int) returns jsonb language sql security definer set search_path=public as $$
with s as (select id,(submitted_at at time zone 'Asia/Jakarta')::date d from practice_sessions where user_id=me() and submitted_at is not null and not locked(tryout_id)),
a as (select s.d,s.id sid,q.snapshot->>'sub' sub,q.answer,coalesce((select (o->>'s')::int from jsonb_array_elements(q.snapshot->'o') o where o->>'k'=q.answer),0) pt from s join session_questions q on q.session_id=s.id),
r as (select * from a where d>(now() at time zone 'Asia/Jakarta')::date-least(greatest(p_days,1),90))
select jsonb_build_object(
 'days',(select jsonb_agg(to_jsonb(x) order by x.tanggal) from (select g::date tanggal,count(distinct r.sid) sesi,count(r.answer) dikerjakan,
   count(*) filter(where r.sub<>'TKP' and r.pt=5) benar,count(*) filter(where r.sub<>'TKP' and r.answer is not null and r.pt=0) salah,
   count(*) filter(where r.sid is not null and r.answer is null) kosong,coalesce(sum(r.pt) filter(where r.sub='TKP'),0) tkp,coalesce(sum(r.pt),0) poin
  from generate_series((now() at time zone 'Asia/Jakarta')::date-(least(greatest(p_days,1),90)-1),(now() at time zone 'Asia/Jakarta')::date,interval '1 day') g left join r on r.d=g::date group by g) x),
 'subs',coalesce((select jsonb_agg(to_jsonb(y)) from (select sub,sum(pt) poin,count(*)*5 maks from r group by sub order by sub) y),'[]')) $$;

-- Seri: skor lalu waktu pengerjaan; jika keduanya sama, peringkat sama.
create or replace function ranking(p_tryout uuid) returns jsonb language plpgsql security definer set search_path=public as $$
begin
 perform me(); if locked(p_tryout) then return '[]'; end if;
 perform finalize(id) from practice_sessions where tryout_id=p_tryout;
 return coalesce((select jsonb_agg(to_jsonb(x) order by x.peringkat) from (
  select rank() over(order by s.score desc,date_trunc('second',s.submitted_at-s.created_at)) peringkat,coalesce(p.display_name,'Peserta') nama,s.score skor,p.id=auth.uid() saya,p.show_in_rank tampil
  from practice_sessions s join profiles p on p.id=s.user_id where s.tryout_id=p_tryout and p.role='user') x where x.tampil or x.saya),'[]');
end $$;
create table homepage_posts(id bigint generated always as identity primary key, kind text not null default 'konten' check(kind in('banner','konten')), draft jsonb not null default '[]', published jsonb, sort int not null default 0, active boolean not null default true);
create table bookmarks(user_id uuid references profiles on delete cascade, session_id uuid references practice_sessions on delete cascade, no int, primary key(user_id,session_id,no));
alter table homepage_posts enable row level security; alter table bookmarks enable row level security;

create function home_content() returns jsonb language sql security definer set search_path=public as $$
select coalesce(jsonb_agg(jsonb_build_object('kind',kind,'blocks',published) order by sort,id),'[]') from homepage_posts where active and published is not null and me() is not null $$;
create function admin_posts() returns setof homepage_posts language plpgsql security definer set search_path=public as $$
begin perform admin(); return query select * from homepage_posts order by sort,id; end $$;
create function save_post(p_id bigint,p_kind text,p_blocks jsonb,p_sort int,p_active boolean,p_publish boolean) returns void language plpgsql security definer set search_path=public as $$
declare uid uuid:=admin();
begin
 if jsonb_typeof(p_blocks)<>'array' or length(p_blocks::text)>50000 then raise exception 'Konten tidak valid'; end if;
 if p_id is null then insert into homepage_posts(kind,draft,published,sort,active) values(p_kind,p_blocks,case when p_publish then p_blocks end,p_sort,p_active);
 else update homepage_posts set kind=p_kind,draft=p_blocks,published=case when p_publish then p_blocks else published end,sort=p_sort,active=p_active where id=p_id; end if;
 insert into audit_logs(actor,action,detail) values(uid,case when p_publish then 'publish_konten' else 'draft_konten' end,p_id::text);
end $$;
create function delete_post(p_id bigint) returns void language plpgsql security definer set search_path=public as $$
begin insert into audit_logs(actor,action,detail) values(admin(),'hapus_konten',p_id::text); delete from homepage_posts where id=p_id; end $$;

create function toggle_bookmark(p_id uuid,p_no int) returns boolean language plpgsql security definer set search_path=public as $$
declare uid uuid:=me();
begin
 delete from bookmarks where user_id=uid and session_id=p_id and no=p_no; if found then return false; end if;
 if not exists(select 1 from practice_sessions where id=p_id and user_id=uid and submitted_at is not null and not locked(tryout_id)) then raise exception 'Belum bisa disimpan'; end if;
 insert into bookmarks values(uid,p_id,p_no); return true;
end $$;
create function my_bookmarks() returns jsonb language sql security definer set search_path=public as $$
select coalesce(jsonb_agg(jsonb_build_object('id',b.session_id,'no',b.no,'q',q.snapshot->>'q')),'[]') from bookmarks b join session_questions q using(session_id,no) where b.user_id=me() $$;
create function delete_session(p_id uuid) returns void language sql security definer set search_path=public as $$
delete from practice_sessions where id=p_id and user_id=me() and submitted_at is null and tryout_id is null $$;

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values('konten','konten',true,2097152,array['image/jpeg','image/png','image/webp']) on conflict do nothing;
create policy konten_upload on storage.objects for insert to authenticated with check(bucket_id='konten' and exists(select 1 from public.profiles where id=auth.uid() and role='admin' and active));
alter table tryouts add column if not exists pg jsonb not null default '{}';
create or replace function save_tryout(p jsonb,p_publish boolean) returns uuid language plpgsql security definer set search_path=public as $$
declare uid uuid:=admin(); tid uuid:=(p->>'id')::uuid; s text; n int; got int;
begin
 if coalesce(trim(p->>'title'),'')='' or (p_publish and (p->>'end')::timestamptz<=now()) then raise exception 'Judul atau jadwal tidak valid'; end if;
 if tid is null then insert into tryouts(title,starts_at,ends_at,minutes) values(p->>'title',(p->>'start')::timestamptz,(p->>'end')::timestamptz,(p->>'min')::int) returning id into tid;
 else update tryouts set title=p->>'title',starts_at=(p->>'start')::timestamptz,ends_at=(p->>'end')::timestamptz,minutes=(p->>'min')::int where id=tid and not published;
  if not found then raise exception 'Hanya draft yang dapat diubah'; end if; delete from tryout_questions where tryout_id=tid; end if;
 update tryouts set pg=coalesce(p->'pg','{}'),published=p_publish where id=tid;
 insert into tryout_questions select tid,q.id,jsonb_build_object('sub',q.subtest,'q',q.body,'e',q.explanation,'o',(select jsonb_agg(jsonb_build_object('t',body,'s',score)) from question_options where question_id=q.id))
 from questions q where not archived and q.id in(select value::bigint from jsonb_array_elements_text(coalesce(p->'ids','[]')));
 foreach s in array array['TWK','TIU','TKP'] loop
  n:=coalesce((p->'n'->>s)::int,0);
  insert into tryout_questions select tid,q.id,jsonb_build_object('sub',q.subtest,'q',q.body,'e',q.explanation,'o',(select jsonb_agg(jsonb_build_object('t',body,'s',score)) from question_options where question_id=q.id))
  from questions q where subtest=s and not archived and not exists(select 1 from tryout_questions t where t.tryout_id=tid and t.question_id=q.id) order by random() limit n;
  get diagnostics got=row_count; if got<n then raise exception 'Stok % tidak cukup',s; end if;
 end loop;
 if not exists(select 1 from tryout_questions where tryout_id=tid) then raise exception 'Tryout belum punya soal'; end if;
 insert into audit_logs(actor,action,detail) values(uid,case when p_publish then 'terbit_tryout' else 'draft_tryout' end,p->>'title');
 return tid;
end $$;
drop function if exists publish_tryout(text,timestamptz,timestamptz,int,int,int,int);
create or replace function admin_tryouts() returns jsonb language plpgsql security definer set search_path=public as $$
begin perform admin(); return coalesce((select jsonb_agg(to_jsonb(t)||jsonb_build_object('ids',(select jsonb_agg(question_id) from tryout_questions where tryout_id=t.id)) order by starts_at desc) from tryouts t),'[]'); end $$;
create or replace function question_stats() returns jsonb language plpgsql security definer set search_path=public as $$
begin perform admin(); return coalesce((select jsonb_agg(to_jsonb(x) order by x.persen) from (
 select q.id,q.subtest,q.difficulty,q.body soal,count(*) dijawab,round(avg((o->>'s')::int)*20) persen
 from session_questions s join practice_sessions p on p.id=s.session_id and p.submitted_at is not null join questions q on q.id=s.question_id, jsonb_array_elements(s.snapshot->'o') o where o->>'k'=s.answer group by q.id) x),'[]'); end $$;
create or replace function passed(p_session uuid) returns boolean language sql stable security definer set search_path=public as $$
select bool_and(coalesce((select sum((o->>'s')::int) from session_questions q,jsonb_array_elements(q.snapshot->'o') o where q.session_id=s.id and q.snapshot->>'sub'=k.key and o->>'k'=q.answer),0)>=k.value::int)
from practice_sessions s join tryouts t on t.id=s.tryout_id, jsonb_each_text(t.pg) k where s.id=p_session $$;
revoke execute on function passed(uuid) from public,anon,authenticated;
alter function tryout_results() rename to tryout_results_raw;
revoke execute on function tryout_results_raw() from public,anon,authenticated;
create function tryout_results() returns jsonb language plpgsql security definer set search_path=public as $$
declare r jsonb:=tryout_results_raw();
begin return coalesce((select jsonb_agg(x||jsonb_build_object('lulus',(select case passed(s.id) when true then 'ya' when false then 'tidak' else '-' end from practice_sessions s join profiles p on p.id=s.user_id join tryouts t on t.id=s.tryout_id where p.username=x->>'username' and t.title=x->>'tryout' limit 1))) from jsonb_array_elements(r) x),'[]'); end $$;
create or replace function my_history(p_from date,p_to date) returns jsonb language sql security definer set search_path=public as $$
select coalesce(jsonb_agg(to_jsonb(x) order by x.submitted_at desc),'[]') from (select id,submitted_at,score,max_score from practice_sessions where user_id=me() and not locked(tryout_id) and (submitted_at at time zone 'Asia/Jakarta')::date between p_from and p_to) x $$;
create policy konten_lihat on storage.objects for select to authenticated using(bucket_id='konten');
create policy konten_hapus on storage.objects for delete to authenticated using(bucket_id='konten' and exists(select 1 from public.profiles where id=auth.uid() and role='admin' and active));
