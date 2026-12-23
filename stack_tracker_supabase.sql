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

alter table public.profiles enable row level security;
alter table public.groups enable row level security;
alter table public.group_members enable row level security;
alter table public.matches enable row level security;
alter table public.match_stats enable row level security;

-- Droits d'accès via l'API : uniquement pour les comptes connectés ; les policies ci-dessous filtrent ensuite les lignes.
grant select, insert, update on public.profiles, public.groups to authenticated;
grant select, insert on public.group_members to authenticated;
grant select, insert, update, delete on public.matches, public.match_stats to authenticated;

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
create policy "matches update creator" on public.matches for update to authenticated using (created_by=auth.uid() and public.is_group_member(group_id)) with check (created_by=auth.uid() and public.is_group_member(group_id));
drop policy if exists "matches delete creator" on public.matches;
create policy "matches delete creator" on public.matches for delete to authenticated using (created_by=auth.uid() and public.is_group_member(group_id));

drop policy if exists "stats read group members" on public.match_stats;
create policy "stats read group members" on public.match_stats for select to authenticated using (exists(select 1 from public.matches m where m.id=match_id and public.is_group_member(m.group_id)));
-- Seul le créateur du match peut y ajouter des stats, et uniquement pour des membres de la ligue.
drop policy if exists "stats insert group members" on public.match_stats;
drop policy if exists "stats insert match creator" on public.match_stats;
create policy "stats insert match creator" on public.match_stats for insert to authenticated with check (exists(select 1 from public.matches m where m.id=match_id and m.created_by=auth.uid() and public.is_group_member(m.group_id)) and exists(select 1 from public.group_members gm where gm.group_id=(select group_id from public.matches where id=match_id) and gm.user_id=player_id));
drop policy if exists "stats update match creator" on public.match_stats;
create policy "stats update match creator" on public.match_stats for update to authenticated using (exists(select 1 from public.matches m where m.id=match_id and m.created_by=auth.uid())) with check (exists(select 1 from public.matches m where m.id=match_id and m.created_by=auth.uid()));
drop policy if exists "stats delete match creator" on public.match_stats;
create policy "stats delete match creator" on public.match_stats for delete to authenticated using (exists(select 1 from public.matches m where m.id=match_id and m.created_by=auth.uid()));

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
