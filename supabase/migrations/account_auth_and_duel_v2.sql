alter table public.csquiz_profiles add column if not exists auth_user_id uuid unique;
alter table public.csquiz_players alter column born drop not null, alter column role drop not null, alter column majors drop not null, alter column team drop not null;
alter table public.csquiz_players add column if not exists age_snapshot integer, add column if not exists active boolean not null default true;
create table if not exists public.csquiz_signup_limits (key text primary key, window_start timestamptz not null, count int not null);
alter table public.csquiz_signup_limits enable row level security;
revoke all on public.csquiz_signup_limits from anon,authenticated,public;
grant select,insert,update on public.csquiz_signup_limits to service_role;
create or replace function public.csquiz_allow_signup(ip text) returns boolean language plpgsql security invoker set search_path='' as $$
declare n int; k text;
begin
  foreach k in array array['global',ip] loop
    insert into public.csquiz_signup_limits(key,window_start,count) values(k,now(),1) on conflict(key) do update set count=case when public.csquiz_signup_limits.window_start<now()-interval '1 hour' then 1 else public.csquiz_signup_limits.count+1 end,window_start=case when public.csquiz_signup_limits.window_start<now()-interval '1 hour' then now() else public.csquiz_signup_limits.window_start end returning count into n;
    if n>(case when k='global' then 120 else 8 end) then return false; end if;
  end loop;
  return true;
end; $$;
revoke all on function public.csquiz_allow_signup(text) from public,anon,authenticated;
grant execute on function public.csquiz_allow_signup(text) to service_role;
create or replace function public.csquiz_action_v2(action text, auth_user uuid, room_code text default null, nickname text default null, guess text default null) returns jsonb
language plpgsql security invoker set search_path = '' as $$
declare
 me public.csquiz_profiles%rowtype;
 r public.csquiz_rooms%rowtype;
 p public.csquiz_players%rowtype;
 a public.csquiz_players%rowtype;
 other public.csquiz_profiles%rowtype;
 t text; code_candidate text;
 my_guesses text[]; other_guesses text[];
 rows jsonb := '[]'::jsonb; n text;
 me_age integer; answer_age integer;
 who uuid; is_host boolean; limit_n int:=8;
begin
 if auth_user is null then raise exception 'Zaloguj się.'; end if;
 select * into me from public.csquiz_profiles where auth_user_id=auth_user;
 if not found then
   if nickname is null or char_length(trim(nickname)) not between 2 and 24 then raise exception 'Podaj nick (2–24 znaki).'; end if;
   insert into public.csquiz_profiles(token_hash,nickname,auth_user_id) values (sha256(convert_to(gen_random_uuid()::text,'UTF8')),trim(nickname),auth_user) on conflict (auth_user_id) do nothing;
   select * into me from public.csquiz_profiles where auth_user_id=auth_user;
 end if;
 if action='register' then action='profile'; end if;
 if action='profile' then
   return jsonb_build_object('nickname',me.nickname,'wins',me.wins,'losses',me.losses,'draws',me.draws,'streak',me.streak,'best',me.best,'leaderboard',(select coalesce(jsonb_agg(z),'[]'::jsonb) from (select q.nickname,q.wins,q.best,q.streak from public.csquiz_profiles q where q.auth_user_id is not null and q.wins>0 order by q.best desc,q.wins desc,q.id limit 10) z));
 end if;
 if action='resume' then
   select code into room_code from public.csquiz_rooms where (host=me.id or guest=me.id) and status in ('waiting','active') and created_at>now()-interval '10 minutes' order by created_at desc limit 1;
   if room_code is null then return null; end if;
   action='state';
 end if;
 if action='create' then
   perform 1 from public.csquiz_profiles where id=me.id for update;
   if exists(select 1 from public.csquiz_profiles where id=me.id and last_room_at>now()-interval '3 seconds') then raise exception 'Odczekaj chwilę przed utworzeniem pokoju.'; end if;
   if exists(select 1 from public.csquiz_rooms where (host=me.id or guest=me.id) and status in ('waiting','active') and created_at>now()-interval '10 minutes') then raise exception 'Masz już aktywny pokój. Wróć do niego lub zamknij.'; end if;
   update public.csquiz_profiles set last_room_at=now() where id=me.id;
   select nick into t from public.csquiz_players where active and team is not null and team<>'' order by random() limit 1;
   -- 8 hex characters; collision retry in transaction.
   loop
     code_candidate=upper(substr(replace(gen_random_uuid()::text,'-',''),1,8));
     insert into public.csquiz_rooms(code,host,answer) values(code_candidate,me.id,t) on conflict do nothing returning * into r;
     exit when found;
   end loop;
   room_code=r.code;
 elsif action='join' then
   select * into r from public.csquiz_rooms where code=upper(trim(room_code)) for update;
   if not found or r.created_at<now()-interval '10 minutes' then raise exception 'Nie znaleziono aktywnego pokoju.'; end if;
   if r.host=me.id then raise exception 'To twój pokój. Druga osoba musi zalogować się na inne konto.';
   elsif r.guest=me.id then null;
   elsif r.guest is not null or r.status<>'waiting' then raise exception 'Pokój jest pełny albo zamknięty.';
   else
     if exists(select 1 from public.csquiz_rooms where (host=me.id or guest=me.id) and status in ('waiting','active') and created_at>now()-interval '10 minutes' and code<>r.code) then raise exception 'Masz już aktywny pokój.'; end if;
     update public.csquiz_rooms set guest=me.id,status='active',started_at=now() where code=r.code returning * into r;
   end if;
 elsif action='state' or action='guess' or action='leave' then
   select * into r from public.csquiz_rooms where code=upper(trim(room_code)) for update;
   if not found or (r.host<>me.id and r.guest is distinct from me.id) then raise exception 'Nie masz dostępu do tego pokoju.'; end if;
 else raise exception 'Nieznana operacja.'; end if;
 is_host=r.host=me.id;
 if r.status='waiting' and r.created_at<now()-interval '10 minutes' then update public.csquiz_rooms set status='cancelled',ended_at=now() where code=r.code returning * into r; end if;
 if r.status='active' and (r.started_at<now()-interval '5 minutes' or action='leave') then
   if action='leave' then who=case when is_host then r.guest else r.host end; else who=null; end if;
   update public.csquiz_rooms set status='finished',winner=who,ended_at=now() where code=r.code returning * into r;
   if who is null then update public.csquiz_profiles set draws=draws+1 where id in (r.host,r.guest);
   else
     update public.csquiz_profiles set wins=wins+1,streak=streak+1,best=greatest(best,streak+1) where id=who;
     update public.csquiz_profiles set losses=losses+1,streak=0 where id in (r.host,r.guest) and id<>who;
   end if;
 elsif r.status='waiting' and action='leave' then
   update public.csquiz_rooms set status='cancelled',ended_at=now() where code=r.code returning * into r;
 end if;
 if action='guess' then
   if r.status<>'active' then raise exception 'Runda nie jest aktywna.'; end if;
   select * into p from public.csquiz_players where nick=guess;
   if not found then raise exception 'Nieznany zawodnik.'; end if;
   my_guesses=case when is_host then r.guesses_host else r.guesses_guest end;
   if cardinality(my_guesses)>=limit_n then raise exception 'Wykorzystano limit prób.'; end if;
   if p.nick=any(my_guesses) then raise exception 'Już zgadywałeś tego zawodnika.'; end if;
   if is_host then update public.csquiz_rooms set guesses_host=array_append(guesses_host,p.nick) where code=r.code returning * into r;
   else update public.csquiz_rooms set guesses_guest=array_append(guesses_guest,p.nick) where code=r.code returning * into r; end if;
   if p.nick=r.answer then who=me.id;
   elsif cardinality(r.guesses_host)>=limit_n and cardinality(r.guesses_guest)>=limit_n then who=null;
   else who=null; end if;
   if p.nick=r.answer or (cardinality(r.guesses_host)>=limit_n and cardinality(r.guesses_guest)>=limit_n) then
     update public.csquiz_rooms set status='finished',winner=who,ended_at=now() where code=r.code returning * into r;
     if who is null then update public.csquiz_profiles set draws=draws+1 where id in (r.host,r.guest);
     else
       update public.csquiz_profiles set wins=wins+1,streak=streak+1,best=greatest(best,streak+1) where id=who;
       update public.csquiz_profiles set losses=losses+1,streak=0 where id in (r.host,r.guest) and id<>who;
     end if;
   end if;
 end if;
 select * into a from public.csquiz_players where nick=r.answer;
 select * into other from public.csquiz_profiles where id=case when is_host then r.guest else r.host end;
 my_guesses=case when is_host then r.guesses_host else r.guesses_guest end;
 other_guesses=case when is_host then r.guesses_guest else r.guesses_host end;
 answer_age=coalesce(extract(year from age(current_date,a.born))::int,a.age_snapshot);
 foreach n in array my_guesses loop
   select * into p from public.csquiz_players where nick=n; me_age=coalesce(extract(year from age(current_date,p.born))::int,p.age_snapshot);
   rows=rows||jsonb_build_array(jsonb_build_object(
      'nick',p.nick,'team',p.team,'country',p.country,'age',me_age,'role',p.role,'majors',p.majors,
      'colors',jsonb_build_array(case when p.nick=a.nick then 'good' else 'wrong' end,case when p.team is null or a.team is null then 'unknown' when p.team=a.team then 'good' else 'wrong' end,case when p.country=a.country then 'good' when public.csquiz_region(p.country)=public.csquiz_region(a.country) then 'near' else 'wrong' end,case when me_age is null or answer_age is null then 'unknown' when me_age=answer_age then 'good' when abs(me_age-answer_age)<=2 then 'near' else 'wrong' end,case when p.role is null or a.role is null then 'unknown' when p.role=a.role then 'good' else 'wrong' end,case when p.majors is null or a.majors is null then 'unknown' when p.majors=a.majors then 'good' when abs(p.majors-a.majors)<=2 then 'near' else 'wrong' end),
      'age_direction',case when me_age<answer_age then '↑' when me_age>answer_age then '↓' else '' end,'majors_direction',case when p.majors<a.majors then '↑' when p.majors>a.majors then '↓' else '' end));
 end loop;
 return jsonb_build_object('code',r.code,'status',r.status,'nickname',me.nickname,'opponent',other.nickname,'opponentGuesses',cardinality(other_guesses),'guesses',rows,'limit',limit_n,'remaining',case when r.status='active' then greatest(0,extract(epoch from r.started_at+interval '5 minutes'-now())::int) else 0 end,
 'result',case when r.status='finished' then case when r.winner is null then 'draw' when r.winner=me.id then 'win' else 'lose' end else null end,
 'answer',case when r.status='finished' then jsonb_build_object('nick',a.nick,'name',a.name,'team',a.team,'country',a.country) else null end);
end;
$$;

revoke all on function public.csquiz_action_v2(text,uuid,text,text,text) from public,anon,authenticated;
grant execute on function public.csquiz_action_v2(text,uuid,text,text,text) to service_role;
