-- STACK TRACKER · Schéma Supabase (à exécuter dans SQL Editor)
create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  riot_name text not null,
  rank text not null default 'Non classé',
  role text not null default 'Flex',
  avatar_url text,
  created_at timestamptz not null default now()
);

create table if not exists public.groups (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  invite_code text not null unique default upper(substr(replace(gen_random_uuid()::text,'-',''),1,8)),
  owner_id uuid not null references auth.users(id),
  created_at timestamptz not null default now()
);

create table if not exists public.group_members (
  group_id uuid not null references public.groups(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  role text not null default 'member',
  joined_at timestamptz not null default now(),
  primary key (group_id,user_id)
);

create table if not exists public.matches (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.groups(id) on delete cascade,
  created_by uuid not null references auth.users(id),
  map text not null,
  won boolean not null,
  played_at date not null default current_date,
  note text,
  created_at timestamptz not null default now()
);

create table if not exists public.match_stats (
  id uuid primary key default gen_random_uuid(),
  match_id uuid not null references public.matches(id) on delete cascade,
  player_id uuid not null references public.profiles(id) on delete cascade,
  agent text not null default '',
  kills integer not null default 0 check(kills >= 0),
  deaths integer not null default 0 check(deaths >= 0),
  assists integer not null default 0 check(assists >= 0),
  acs integer not null default 0 check(acs >= 0),
  headshots numeric(5,2) not null default 0 check(headshots between 0 and 100),
  clutches integer not null default 0 check(clutches >= 0),
  created_at timestamptz not null default now(),
  unique(match_id,player_id)
);

create index if not exists matches_group_date_idx on public.matches(group_id,played_at desc);
create index if not exists match_stats_match_idx on public.match_stats(match_id);
create index if not exists group_members_user_idx on public.group_members(user_id);

-- Limites de saisie. « not valid » : les lignes déjà enregistrées ne bloquent pas l'installation, les nouvelles sont contrôlées.
-- La date accepte un jour d'avance, car la base est à l'heure UTC.
alter table public.profiles drop constraint if exists profiles_name_limits;
alter table public.profiles add constraint profiles_name_limits check (char_length(btrim(riot_name)) between 1 and 40) not valid;
alter table public.profiles drop constraint if exists profiles_texts_limits;
alter table public.profiles add constraint profiles_texts_limits check (char_length(rank)<=40 and char_length(role)<=40 and char_length(avatar_url)<=500) not valid;
alter table public.groups drop constraint if exists groups_name_limits;
alter table public.groups add constraint groups_name_limits check (char_length(btrim(name)) between 1 and 60) not valid;
alter table public.matches drop constraint if exists matches_texts_limits;
alter table public.matches add constraint matches_texts_limits check (char_length(btrim(map)) between 1 and 30 and char_length(note)<=200) not valid;
alter table public.matches drop constraint if exists matches_date_limits;
alter table public.matches add constraint matches_date_limits check (played_at between date '2020-06-01' and current_date+1) not valid;
alter table public.match_stats drop constraint if exists match_stats_max_limits;
alter table public.match_stats add constraint match_stats_max_limits check (kills<=100 and deaths<=100 and assists<=100 and acs<=1000 and clutches<=30 and char_length(agent)<=30) not valid;

-- Cinq joueurs maximum par match. Le verrou évite que deux joueurs prennent la dernière place en même temps.
create or replace function public.limit_match_players()
returns trigger language plpgsql security definer set search_path=public
as $$
begin
  perform 1 from public.matches where id=new.match_id for update;
  if (select count(*) from public.match_stats where match_id=new.match_id and player_id<>new.player_id)>=5 then raise exception 'Ce match compte déjà 5 joueurs.'; end if;
  return new;
end; $$;
revoke all on function public.limit_match_players() from public;
drop trigger if exists match_players_limit on public.match_stats;
create trigger match_players_limit before insert or update of match_id on public.match_stats for each row execute function public.limit_match_players();

alter table public.profiles enable row level security;
alter table public.groups enable row level security;
alter table public.group_members enable row level security;
alter table public.matches enable row level security;
alter table public.match_stats enable row level security;

-- Droits d'accès via l'API : uniquement pour les comptes connectés ; les policies ci-dessous filtrent ensuite les lignes.
revoke all on public.profiles, public.groups, public.group_members, public.matches, public.match_stats from anon, authenticated;
grant select, insert, update on public.profiles to authenticated;
grant select, insert, delete on public.groups to authenticated;
grant update (name) on public.groups to authenticated;
grant select, insert on public.group_members to authenticated;
grant select, insert, delete on public.matches to authenticated;
grant update (map, won, played_at, note) on public.matches to authenticated;
grant select, insert, update, delete on public.match_stats to authenticated;

-- Helpers RLS en SECURITY DEFINER pour éviter les récursions entre policies.
create or replace function public.is_group_member(gid uuid)
returns boolean language sql stable security definer set search_path=public
as $$ select exists(select 1 from public.group_members gm where gm.group_id=gid and gm.user_id=auth.uid()); $$;
revoke all on function public.is_group_member(uuid) from public;
grant execute on function public.is_group_member(uuid) to authenticated;

create or replace function public.shares_group_with(uid uuid)
returns boolean language sql stable security definer set search_path=public
as $$ select exists(select 1 from public.group_members mine join public.group_members theirs on theirs.group_id=mine.group_id where mine.user_id=auth.uid() and theirs.user_id=uid); $$;
revoke all on function public.shares_group_with(uuid) from public;
grant execute on function public.shares_group_with(uuid) to authenticated;

create or replace function public.is_group_owner(gid uuid)
returns boolean language sql stable security definer set search_path=public
as $$ select exists(select 1 from public.groups g where g.id=gid and g.owner_id=auth.uid()); $$;
revoke all on function public.is_group_owner(uuid) from public;
grant execute on function public.is_group_owner(uuid) to authenticated;

-- Un match peut être corrigé par son auteur ou par le capitaine, tant qu'ils sont dans la ligue.
create or replace function public.can_manage_match(mid uuid)
returns boolean language sql stable security definer set search_path=public
as $$ select exists(select 1 from public.matches m where m.id=mid and public.is_group_member(m.group_id) and (m.created_by=auth.uid() or public.is_group_owner(m.group_id))); $$;
revoke all on function public.can_manage_match(uuid) from public;
grant execute on function public.can_manage_match(uuid) to authenticated;

create or replace function public.is_match_player(mid uuid, pid uuid)
returns boolean language sql stable security definer set search_path=public
as $$ select exists(select 1 from public.matches m join public.group_members gm on gm.group_id=m.group_id where m.id=mid and gm.user_id=pid and public.is_group_member(m.group_id)); $$;
revoke all on function public.is_match_player(uuid,uuid) from public;
grant execute on function public.is_match_player(uuid,uuid) to authenticated;

-- Gestion de la ligue. Le capitaine est groups.owner_id.
create or replace function public.renew_invite_code(gid uuid)
returns text language plpgsql security definer set search_path=public
as $$
declare new_code text;
begin
  if not public.is_group_owner(gid) then raise exception 'Seul le capitaine peut changer le code.'; end if;
  update public.groups set invite_code=upper(substr(replace(gen_random_uuid()::text,'-',''),1,8)) where id=gid returning invite_code into new_code;
  return new_code;
end; $$;
revoke all on function public.renew_invite_code(uuid) from public;
grant execute on function public.renew_invite_code(uuid) to authenticated;

-- Retirer un joueur change aussi le code, sinon il pourrait revenir aussitôt.
create or replace function public.remove_member(gid uuid, member uuid)
returns text language plpgsql security definer set search_path=public
as $$
begin
  if not public.is_group_owner(gid) then raise exception 'Seul le capitaine peut retirer un joueur.'; end if;
  if member=auth.uid() then raise exception 'Le capitaine ne peut pas se retirer lui-même.'; end if;
  delete from public.group_members where group_id=gid and user_id=member;
  if not found then raise exception 'Ce joueur ne fait plus partie de la ligue.'; end if;
  return public.renew_invite_code(gid);
end; $$;
revoke all on function public.remove_member(uuid,uuid) from public;
grant execute on function public.remove_member(uuid,uuid) to authenticated;

create or replace function public.leave_group(gid uuid)
returns void language plpgsql security definer set search_path=public
as $$
begin
  if public.is_group_owner(gid) then raise exception 'Nomme un autre capitaine avant de quitter la ligue.'; end if;
  delete from public.group_members where group_id=gid and user_id=auth.uid();
end; $$;
revoke all on function public.leave_group(uuid) from public;
grant execute on function public.leave_group(uuid) to authenticated;

create or replace function public.transfer_group(gid uuid, new_owner uuid)
returns void language plpgsql security definer set search_path=public
as $$
begin
  if not public.is_group_owner(gid) then raise exception 'Seul le capitaine peut nommer son successeur.'; end if;
  if not exists(select 1 from public.group_members where group_id=gid and user_id=new_owner) then raise exception 'Ce joueur ne fait pas partie de la ligue.'; end if;
  update public.groups set owner_id=new_owner where id=gid;
  update public.group_members set role=case when user_id=new_owner then 'owner' else 'member' end where group_id=gid;
end; $$;
revoke all on function public.transfer_group(uuid,uuid) from public;
grant execute on function public.transfer_group(uuid,uuid) to authenticated;

create or replace function public.join_group_by_code(invite_code_input text)
returns public.groups language plpgsql security definer set search_path=public
as $$
declare found_group public.groups;
begin
  if auth.uid() is null then raise exception 'Connecte-toi avant de rejoindre un groupe.'; end if;
  select * into found_group from public.groups where invite_code=upper(trim(invite_code_input));
  if found_group.id is null then raise exception 'Code de groupe invalide.'; end if;
  insert into public.group_members(group_id,user_id,role) values(found_group.id,auth.uid(),'member') on conflict do nothing;
  return found_group;
end; $$;
revoke all on function public.join_group_by_code(text) from public;
grant execute on function public.join_group_by_code(text) to authenticated;

-- Profils : lecture de son profil et de ceux des membres de ses ligues, modification de son propre profil.
drop policy if exists "profiles read authenticated" on public.profiles;
drop policy if exists "profiles read shared groups" on public.profiles;
create policy "profiles read shared groups" on public.profiles for select to authenticated using (id=auth.uid() or public.shares_group_with(id));
drop policy if exists "profiles insert self" on public.profiles;
create policy "profiles insert self" on public.profiles for insert to authenticated with check (id=auth.uid());
drop policy if exists "profiles update self" on public.profiles;
create policy "profiles update self" on public.profiles for update to authenticated using (id=auth.uid()) with check (id=auth.uid());

-- Groupes : création par le propriétaire, lecture par les membres.
drop policy if exists "groups read members" on public.groups;
create policy "groups read members" on public.groups for select to authenticated using (public.is_group_member(id) or owner_id=auth.uid());
drop policy if exists "groups create owner" on public.groups;
create policy "groups create owner" on public.groups for insert to authenticated with check (owner_id=auth.uid());
drop policy if exists "groups update owner" on public.groups;
create policy "groups update owner" on public.groups for update to authenticated using (owner_id=auth.uid()) with check (owner_id=auth.uid());

drop policy if exists "groups delete owner" on public.groups;
create policy "groups delete owner" on public.groups for delete to authenticated using (owner_id=auth.uid());

-- Membres : chaque membre peut voir la liste du groupe ; ajout du créateur et RPC pour rejoindre.
drop policy if exists "members read own groups" on public.group_members;
create policy "members read own groups" on public.group_members for select to authenticated using (public.is_group_member(group_id) or user_id=auth.uid());
drop policy if exists "members add self to owned group" on public.group_members;
create policy "members add self to owned group" on public.group_members for insert to authenticated with check (user_id=auth.uid() and exists(select 1 from public.groups g where g.id=group_id and g.owner_id=auth.uid()));

-- Matchs et stats visibles uniquement aux membres de la ligue.
drop policy if exists "matches read members" on public.matches;
create policy "matches read members" on public.matches for select to authenticated using (public.is_group_member(group_id));
drop policy if exists "matches insert members" on public.matches;
create policy "matches insert members" on public.matches for insert to authenticated with check (created_by=auth.uid() and public.is_group_member(group_id));
drop policy if exists "matches update creator" on public.matches;
drop policy if exists "matches update manager" on public.matches;
create policy "matches update manager" on public.matches for update to authenticated using (public.can_manage_match(id)) with check (public.is_group_member(group_id));
drop policy if exists "matches delete creator" on public.matches;
drop policy if exists "matches delete manager" on public.matches;
create policy "matches delete manager" on public.matches for delete to authenticated using (public.can_manage_match(id));

drop policy if exists "stats read group members" on public.match_stats;
create policy "stats read group members" on public.match_stats for select to authenticated using (exists(select 1 from public.matches m where m.id=match_id and public.is_group_member(m.group_id)));
-- Stats : chaque joueur n'écrit que les siennes, dans les matchs de ses ligues. Même le capitaine ne touche pas à celles des autres.
drop policy if exists "stats insert group members" on public.match_stats;
drop policy if exists "stats insert match creator" on public.match_stats;
drop policy if exists "stats insert manager" on public.match_stats;
drop policy if exists "stats update match creator" on public.match_stats;
drop policy if exists "stats update manager" on public.match_stats;
drop policy if exists "stats delete match creator" on public.match_stats;
drop policy if exists "stats delete manager" on public.match_stats;
drop policy if exists "stats insert self" on public.match_stats;
drop policy if exists "stats update self" on public.match_stats;
drop policy if exists "stats delete self" on public.match_stats;
create policy "stats insert self" on public.match_stats for insert to authenticated with check (player_id=auth.uid() and public.is_match_player(match_id,auth.uid()));
create policy "stats update self" on public.match_stats for update to authenticated using (player_id=auth.uid() and public.is_match_player(match_id,auth.uid())) with check (player_id=auth.uid() and public.is_match_player(match_id,auth.uid()));
create policy "stats delete self" on public.match_stats for delete to authenticated using (player_id=auth.uid() and public.is_match_player(match_id,auth.uid()));

-- Active le flux Realtime pour l'historique et les membres.
do $$ begin
  alter publication supabase_realtime add table public.matches;
exception when duplicate_object then null; when undefined_object then null; end $$;
do $$ begin
  alter publication supabase_realtime add table public.group_members;
exception when duplicate_object then null; when undefined_object then null; end $$;

do $$ begin
  alter publication supabase_realtime add table public.match_stats;
exception when duplicate_object then null; when undefined_object then null; end $$;
