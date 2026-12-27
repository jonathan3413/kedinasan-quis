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
