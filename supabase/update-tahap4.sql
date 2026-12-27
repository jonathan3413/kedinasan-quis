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
