create or replace function admin_overview() returns jsonb language plpgsql security definer set search_path=public as $$
begin perform admin(); return jsonb_build_object(
 'users',coalesce((select jsonb_agg(to_jsonb(x) order by x.username) from (select p.*,max(s.created_at) as last,count(s.submitted_at) as done from profiles p left join practice_sessions s on s.user_id=p.id group by p.id) x),'[]'),
 'sessions',(select count(*) from practice_sessions),'tryouts',(select count(*) from tryouts),
 'questions',coalesce((select jsonb_agg(to_jsonb(y)) from (select subtest,difficulty,count(*) n from questions where not archived group by 1,2 order by 1,2) y),'[]'),
 'audit',coalesce((select jsonb_agg(to_jsonb(z)) from (select a.at,a.action,a.detail,p.username from audit_logs a left join profiles p on p.id=a.actor order by a.id desc limit 50) z),'[]'));
end $$;
create or replace function admin_user_days(p_id uuid) returns jsonb language plpgsql security definer set search_path=public as $$
begin perform admin(); return coalesce((select jsonb_agg(to_jsonb(x) order by x.tanggal desc) from (select (submitted_at at time zone 'Asia/Jakarta')::date tanggal,count(*) sesi,sum(score) poin,sum(max_score) maks from practice_sessions where user_id=p_id and submitted_at is not null group by 1) x),'[]'); end $$;
