create table public.csquiz_players (
 nick text primary key, name text not null, team text not null, country text not null, born date not null, role text not null, majors integer not null check (majors>=0)
);
create table public.csquiz_profiles (
 id uuid primary key default gen_random_uuid(), token_hash bytea unique not null,
 nickname text not null check (char_length(nickname) between 1 and 24),
 wins int not null default 0, losses int not null default 0, draws int not null default 0,
 streak int not null default 0, best int not null default 0,
 created_at timestamptz not null default now(), last_room_at timestamptz
);
create table public.csquiz_rooms (
 code text primary key, host uuid not null references public.csquiz_profiles(id),
 guest uuid references public.csquiz_profiles(id), answer text not null references public.csquiz_players(nick),
 guesses_host text[] not null default '{}', guesses_guest text[] not null default '{}',
 status text not null default 'waiting' check(status in ('waiting','active','finished','cancelled')),
 winner uuid references public.csquiz_profiles(id), created_at timestamptz not null default now(),
 started_at timestamptz, ended_at timestamptz, check(host<>guest)
);
create index csquiz_room_host_idx on public.csquiz_rooms(host);
create index csquiz_room_guest_idx on public.csquiz_rooms(guest);
create index csquiz_profiles_best_idx on public.csquiz_profiles(best desc,wins desc);
alter table public.csquiz_players enable row level security;
alter table public.csquiz_profiles enable row level security;
alter table public.csquiz_rooms enable row level security;
revoke all on public.csquiz_players,public.csquiz_profiles,public.csquiz_rooms from anon,authenticated,public;
grant select,insert,update on public.csquiz_players,public.csquiz_profiles,public.csquiz_rooms to service_role;
create or replace function public.csquiz_region(c text) returns text language sql immutable set search_path = '' as $$
 select case when c in ('RU','UA','BY','KZ') then 'CIS' when c in ('US','CA') then 'NA' when c in ('BR','AR') then 'SA' when c in ('IL','TR') then 'ME' when c='GT' then 'CA' else 'EU' end
$$;
create or replace function public.csquiz_action(action text, token text default null, room_code text default null, nickname text default null, guess text default null) returns jsonb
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
 if action='register' then
   if nickname is null or char_length(trim(nickname)) not between 1 and 24 then raise exception 'Podaj nick (1–24 znaki).'; end if;
   -- Serialise registrations to cap unauthenticated account creation globally.
   perform pg_advisory_xact_lock(8911047);
   if (select count(*) from public.csquiz_profiles where created_at>now()-interval '1 minute')>=60 then raise exception 'Za dużo nowych profili. Spróbuj za minutę.'; end if;
   t=gen_random_uuid()::text || gen_random_uuid()::text;
   insert into public.csquiz_profiles(token_hash,nickname) values (sha256(convert_to(t,'UTF8')),trim(nickname)) returning * into me;
   return jsonb_build_object('token',t,'nickname',me.nickname,'wins',0,'losses',0,'draws',0,'streak',0,'best',0);
 end if;
 if token is null or char_length(token)<>72 then raise exception 'Sesja nieprawidłowa.'; end if;
 select * into me from public.csquiz_profiles where token_hash=sha256(convert_to(token,'UTF8'));
 if not found then raise exception 'Sesja nieprawidłowa.'; end if;
 if action='profile' then
   return jsonb_build_object('nickname',me.nickname,'wins',me.wins,'losses',me.losses,'draws',me.draws,'streak',me.streak,'best',me.best,'leaderboard',(select coalesce(jsonb_agg(z),'[]'::jsonb) from (select q.nickname,q.wins,q.best,q.streak from public.csquiz_profiles q where q.wins>0 order by q.best desc,q.wins desc,q.id limit 10) z));
 end if;
 if action='create' then
   perform 1 from public.csquiz_profiles where id=me.id for update;
   if exists(select 1 from public.csquiz_profiles where id=me.id and last_room_at>now()-interval '3 seconds') then raise exception 'Odczekaj chwilę przed utworzeniem pokoju.'; end if;
   if exists(select 1 from public.csquiz_rooms where (host=me.id or guest=me.id) and status in ('waiting','active') and created_at>now()-interval '10 minutes') then raise exception 'Masz już aktywny pokój. Wróć do niego lub zamknij.'; end if;
   update public.csquiz_profiles set last_room_at=now() where id=me.id;
   select nick into t from public.csquiz_players order by random() limit 1;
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
   if r.host=me.id or r.guest=me.id then null;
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
 answer_age=extract(year from age(current_date,a.born))::int;
 foreach n in array my_guesses loop
   select * into p from public.csquiz_players where nick=n; me_age=extract(year from age(current_date,p.born))::int;
   rows=rows||jsonb_build_array(jsonb_build_object(
      'nick',p.nick,'team',p.team,'country',p.country,'age',me_age,'role',p.role,'majors',p.majors,
      'colors',jsonb_build_array(case when p.nick=a.nick then 'good' else 'wrong' end,case when p.team=a.team then 'good' else 'wrong' end,case when p.country=a.country then 'good' when public.csquiz_region(p.country)=public.csquiz_region(a.country) then 'near' else 'wrong' end,case when me_age=answer_age then 'good' when abs(me_age-answer_age)<=2 then 'near' else 'wrong' end,case when p.role=a.role then 'good' else 'wrong' end,case when p.majors=a.majors then 'good' when abs(p.majors-a.majors)<=2 then 'near' else 'wrong' end),
      'age_direction',case when me_age<answer_age then '↑' when me_age>answer_age then '↓' else '' end,'majors_direction',case when p.majors<a.majors then '↑' when p.majors>a.majors then '↓' else '' end));
 end loop;
 return jsonb_build_object('code',r.code,'status',r.status,'nickname',me.nickname,'opponent',other.nickname,'opponentGuesses',cardinality(other_guesses),'guesses',rows,'limit',limit_n,'remaining',case when r.status='active' then greatest(0,extract(epoch from r.started_at+interval '5 minutes'-now())::int) else 0 end,
 'result',case when r.status='finished' then case when r.winner is null then 'draw' when r.winner=me.id then 'win' else 'lose' end else null end,
 'answer',case when r.status='finished' then jsonb_build_object('nick',a.nick,'name',a.name,'team',a.team,'country',a.country) else null end);
end;
$$;
revoke execute on function public.csquiz_action(text,text,text,text,text) from public,anon,authenticated;
grant execute on function public.csquiz_action(text,text,text,text,text) to service_role;
revoke execute on function public.csquiz_region(text) from public,anon,authenticated;
grant execute on function public.csquiz_region(text) to service_role;
insert into public.csquiz_players(nick,name,team,country,born,role,majors) values
('m0NESY','Ilya Osipov','Falcons','RU','2005-05-01','AWPer',5),
('ZywOo','Mathieu Herbaut','Vitality','FR','2000-11-09','AWPer',9),
('donk','Danil Kryshkovets','Spirit','RU','2007-01-25','Rifler',3),
('NiKo','Nikola Kovač','Falcons','BA','1997-02-16','Rifler',15),
('s1mple','Oleksandr Kostyliev','BC.Game','UA','1997-10-02','AWPer',13),
('ropz','Robin Kool','Vitality','EE','1999-12-22','Rifler',11),
('apEX','Dan Madesclaire','Vitality','FR','1993-02-22','IGL',20),
('flameZ','Shahar Shushan','Vitality','IL','2003-06-22','Rifler',6),
('mezii','William Merriman','Vitality','GB','1998-10-15','Rifler',5),
('frozen','David Čerňanský','FaZe','SK','2002-07-18','Rifler',8),
('broky','Helvijs Saukants','FaZe','LV','2001-02-14','AWPer',7),
('karrigan','Finn Andersen','FaZe','DK','1990-04-14','IGL',19),
('EliGE','Jonathan Jablonowski','FaZe','US','1997-07-16','Rifler',12),
('rain','Håvard Nygaard','FaZe','NO','1994-08-27','Rifler',18),
('b1t','Valerii Vakhovskyi','NAVI','UA','2003-01-05','Rifler',7),
('Aleksib','Aleksi Virolainen','NAVI','FI','1997-03-30','IGL',10),
('iM','Ivan Mihai','NAVI','RO','1999-07-29','Rifler',5),
('jL','Justinas Lekavicius','NAVI','LT','1999-09-29','Rifler',5),
('w0nderful','Ihor Zhdanov','NAVI','UA','2004-12-14','AWPer',5),
('sh1ro','Dmitriy Sokolov','Spirit','RU','2001-07-15','AWPer',7),
('chopper','Leonid Vishnyakov','Spirit','RU','1997-02-04','IGL',9),
('zont1x','Myroslav Plakhotia','Spirit','UA','2005-07-20','Rifler',3),
('magixx','Boris Vorobiev','Spirit','RU','2003-06-03','Rifler',6),
('Jimpphat','Jimi Salo','MOUZ','FI','2006-09-09','Rifler',4),
('Brollan','Ludvig Brolin','MOUZ','SE','2002-06-17','Rifler',8),
('torzsi','Ádám Torzsás','MOUZ','HU','2002-05-02','AWPer',6),
('xertioN','Dorian Berman','MOUZ','IL','2004-07-22','Rifler',6),
('Spinx','Lotan Giladi','MOUZ','IL','2000-09-13','Rifler',7),
('TeSeS','René Madsen','Falcons','DK','2000-12-12','Rifler',7),
('kyxsan','Damjan Stoilkovski','Falcons','MK','2000-05-26','IGL',4),
('XANTARES','İsmailcan Dörtkardeş','Eternal Fire','TR','1995-08-07','Rifler',7),
('woxic','Özgür Eker','Eternal Fire','TR','1998-09-02','AWPer',7),
('MAJ3R','Engin Küpeli','Eternal Fire','TR','1991-01-25','IGL',6),
('Wicadia','Ali Haydar Yalçın','Eternal Fire','TR','2005-01-16','Rifler',3),
('KSCERATO','Kaike Cerato','FURIA','BR','1999-09-12','Rifler',10),
('yuurih','Yuri Santos','FURIA','BR','1999-12-22','Rifler',10),
('FalleN','Gabriel Toledo','FURIA','BR','1991-05-30','IGL',17),
('YEKINDAR','Mareks Gaļinskis','FURIA','LV','1999-10-04','Rifler',8),
('NAF','Keith Markovic','Liquid','CA','1997-11-24','Rifler',15),
('Twistzz','Russel Van Dulken','Liquid','CA','1999-11-14','Rifler',12),
('ultimate','Roland Tomkowiak','Liquid','PL','2003-11-19','AWPer',2),
('NertZ','Guy Iluz','Liquid','IL','1999-07-12','Rifler',5),
('siuhy','Kamil Szkaradek','Liquid','PL','2002-08-26','IGL',6),
('Snax','Janusz Pogorzelski','G2','PL','1993-07-05','IGL',16),
('huNter-','Nemanja Kovač','G2','BA','1996-01-03','Rifler',10),
('malbsMd','Mario Samayoa','G2','GT','2002-10-17','Rifler',3),
('HeavyGod','Nikita Martynenko','G2','IL','2002-10-31','Rifler',3),
('JDC','Jon de Castro','BIG','DE','2000-04-25','Rifler',4),
('tabseN','Johannes Wodarz','BIG','DE','1995-04-05','IGL',13),
('Krimbo','Karim Moussa','BIG','DE','2002-09-30','Rifler',5),
('SunPayus','Álvaro García','HEROIC','ES','1998-11-19','AWPer',7),
('tN1R','Andrey Tatarinovich','HEROIC','BY','2001-08-24','Rifler',2),
('REZ','Fredrik Sterner','GamerLegion','SE','1998-01-11','Rifler',10),
('FL4MUS','Timur Maryev','Virtus.pro','RU','2004-11-27','Rifler',2),
('Ewjerkz','Michel Magalhães','NIP','PT','2000-05-26','Rifler',3),
('headtr1ck','Daniil Valitov','B8','UA','2004-06-30','AWPer',3);