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
