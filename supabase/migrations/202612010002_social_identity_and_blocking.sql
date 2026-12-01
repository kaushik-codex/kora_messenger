-- Phase 3: Social Identity, Atomic @Handle Reservation, Search Indexes, Avatars & Blocking
-- Note: Also backfills profiles/user_settings for any auth.users created before Phase 2 SQL ran.

-- 1. Backfill existing auth.users rows safely
insert into public.profiles (id, display_name)
select
  u.id,
  coalesce(nullif(trim(u.raw_user_meta_data ->> 'display_name'), ''), '')
from auth.users u
on conflict (id) do nothing;

insert into public.user_settings (user_id)
select p.id
from public.profiles p
on conflict (user_id) do nothing;

-- 2. Search indexes for fast case-insensitive @handle and display_name lookup
create index if not exists profiles_username_pattern_idx
  on public.profiles (lower(username) text_pattern_ops)
  where username is not null;

create index if not exists profiles_display_name_pattern_idx
  on public.profiles (lower(display_name) text_pattern_ops);

create index if not exists profiles_last_seen_idx
  on public.profiles (last_seen_at desc);

-- 3. Username reservations table (atomic lock + cooldown protection)
create table if not exists public.username_reservations (
  username_lower text primary key,
  user_id uuid not null references public.profiles(id) on delete cascade,
  status text not null default 'active' check (status in ('active', 'cooldown')),
  reserved_until timestamptz,
  created_at timestamptz not null default now()
);

create index if not exists username_reservations_user_idx
  on public.username_reservations (user_id);

alter table public.username_reservations enable row level security;

drop policy if exists "Users can view own username reservations" on public.username_reservations;
create policy "Users can view own username reservations"
  on public.username_reservations
  for select
  to authenticated
  using (auth.uid() = user_id);

-- Backfill reservations for any existing profiles with usernames
insert into public.username_reservations (username_lower, user_id, status)
select lower(username), id, 'active'
from public.profiles
where username is not null
on conflict (username_lower) do nothing;

-- 4. Validation & reservation helpers
create or replace function public.is_valid_kora_username(p_username text)
returns boolean
language sql
immutable
as $$
  select p_username is not null
    and p_username ~ '^[a-zA-Z0-9._]{3,24}$'
    and p_username !~ '^[._]'
    and p_username !~ '[._]$'
    and p_username !~ '[._]{2,}';
$$;

create or replace function public.is_reserved_system_username(p_username_lower text)
returns boolean
language sql
immutable
as $$
  select p_username_lower = any (array[
    'admin', 'administrator', 'support', 'help', 'kora', 'system',
    'root', 'moderator', 'official', 'security', 'staff', 'team',
    'api', 'auth', 'chats', 'discover', 'meetings', 'meeting',
    'notifications', 'settings', 'search', 'u', 'me', 'null', 'undefined'
  ]);
$$;

-- Check @handle availability without leaking other users' private records
create or replace function public.check_username_available(p_username text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_trimmed text := regexp_replace(trim(coalesce(p_username, '')), '^@+', '');
  v_lower text := lower(v_trimmed);
  v_taken boolean;
begin
  if not public.is_valid_kora_username(v_trimmed) then
    return jsonb_build_object(
      'available', false,
      'normalized', v_lower,
      'reason', 'Use 3–24 letters, numbers, dots, or underscores without leading/trailing/consecutive symbols.'
    );
  end if;

  if public.is_reserved_system_username(v_lower) then
    return jsonb_build_object(
      'available', false,
      'normalized', v_lower,
      'reason', 'This handle is reserved.'
    );
  end if;

  select exists (
    select 1
    from public.profiles p
    where lower(p.username) = v_lower
      and (v_uid is null or p.id <> v_uid)
  ) or exists (
    select 1
    from public.username_reservations r
    where r.username_lower = v_lower
      and (v_uid is null or r.user_id <> v_uid)
      and (r.status = 'active' or (r.status = 'cooldown' and r.reserved_until > now()))
  ) into v_taken;

  if v_taken then
    return jsonb_build_object(
      'available', false,
      'normalized', v_lower,
      'reason', '@' || v_trimmed || ' is already taken.'
    );
  end if;

  return jsonb_build_object(
    'available', true,
    'normalized', v_lower,
    'reason', null
  );
end;
$$;

revoke all on function public.check_username_available(text) from public;
grant execute on function public.check_username_available(text) to authenticated;

-- Atomically claim or change a user's @handle with 14-day cooldown enforcement
create or replace function public.reserve_username(p_username text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_trimmed text := regexp_replace(trim(coalesce(p_username, '')), '^@+', '');
  v_lower text := lower(v_trimmed);
  v_current_username text;
  v_changed_at timestamptz;
  v_next_allowed timestamptz;
  v_cooldown interval := interval '14 days';
begin
  if v_uid is null then
    raise exception 'Authentication required.' using errcode = '42501';
  end if;

  if not public.is_valid_kora_username(v_trimmed) then
    raise exception 'Invalid handle format.' using errcode = '22023';
  end if;

  if public.is_reserved_system_username(v_lower) then
    raise exception 'This handle is reserved.' using errcode = '22023';
  end if;

  -- Ensure profile exists even if auth user predates trigger
  insert into public.profiles (id) values (v_uid) on conflict (id) do nothing;

  select username, username_changed_at
  into v_current_username, v_changed_at
  from public.profiles
  where id = v_uid
  for update;

  -- Allow case-only casing updates on the same handle without cooldown penalty
  if v_current_username is not null
     and lower(v_current_username) <> v_lower
     and v_changed_at is not null
     and v_changed_at + v_cooldown > now() then
    v_next_allowed := v_changed_at + v_cooldown;
    raise exception 'You can change your handle again after %.',
      to_char(v_next_allowed at time zone 'UTC', 'YYYY-MM-DD')
      using errcode = 'P0001';
  end if;

  -- Purge expired cooldown reservations
  delete from public.username_reservations
  where username_lower = v_lower
    and status = 'cooldown'
    and reserved_until <= now();

  -- Verify nobody else holds this handle
  if exists (
    select 1 from public.username_reservations
    where username_lower = v_lower and user_id <> v_uid
  ) or exists (
    select 1 from public.profiles
    where lower(username) = v_lower and id <> v_uid
  ) then
    raise exception '@% is already taken.', v_trimmed using errcode = '23505';
  end if;

  -- Hold previous handle briefly on cooldown if changing to a different handle
  if v_current_username is not null and lower(v_current_username) <> v_lower then
    update public.username_reservations
    set status = 'cooldown',
        reserved_until = now() + v_cooldown
    where username_lower = lower(v_current_username)
      and user_id = v_uid;
  end if;

  insert into public.username_reservations (username_lower, user_id, status, reserved_until)
  values (v_lower, v_uid, 'active', null)
  on conflict (username_lower) do update
    set user_id = excluded.user_id,
        status = 'active',
        reserved_until = null;

  update public.profiles
  set username = v_trimmed,
      username_changed_at = case
        when v_current_username is null or lower(v_current_username) <> v_lower
          then now()
        else v_changed_at
      end
  where id = v_uid
  returning username_changed_at into v_changed_at;

  return jsonb_build_object(
    'username', v_trimmed,
    'changed_at', v_changed_at,
    'next_change_at', v_changed_at + v_cooldown
  );
end;
$$;

revoke all on function public.reserve_username(text) from public;
grant execute on function public.reserve_username(text) to authenticated;

-- 5. Blocked users & user reports
create table if not exists public.blocked_users (
  blocker_id uuid not null references public.profiles(id) on delete cascade,
  blocked_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (blocker_id, blocked_id),
  constraint blocked_users_no_self check (blocker_id <> blocked_id)
);

create index if not exists blocked_users_blocked_idx
  on public.blocked_users (blocked_id);

alter table public.blocked_users enable row level security;

drop policy if exists "Users can view own blocks" on public.blocked_users;
create policy "Users can view own blocks"
  on public.blocked_users
  for select
  to authenticated
  using (auth.uid() = blocker_id);

drop policy if exists "Users can block others" on public.blocked_users;
create policy "Users can block others"
  on public.blocked_users
  for insert
  to authenticated
  with check (auth.uid() = blocker_id and blocker_id <> blocked_id);

drop policy if exists "Users can unblock others" on public.blocked_users;
create policy "Users can unblock others"
  on public.blocked_users
  for delete
  to authenticated
  using (auth.uid() = blocker_id);

create or replace function public.is_blocked_between(p_user_a uuid, p_user_b uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.blocked_users b
    where (b.blocker_id = p_user_a and b.blocked_id = p_user_b)
       or (b.blocker_id = p_user_b and b.blocked_id = p_user_a)
  );
$$;

create table if not exists public.user_reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid not null references public.profiles(id) on delete cascade,
  reported_user_id uuid not null references public.profiles(id) on delete cascade,
  reason text not null check (char_length(trim(reason)) between 2 and 120),
  details text not null default '' check (char_length(details) <= 1000),
  created_at timestamptz not null default now(),
  constraint user_reports_no_self check (reporter_id <> reported_user_id)
);

alter table public.user_reports enable row level security;

drop policy if exists "Users can submit reports" on public.user_reports;
create policy "Users can submit reports"
  on public.user_reports
  for insert
  to authenticated
  with check (auth.uid() = reporter_id and reporter_id <> reported_user_id);

drop policy if exists "Users can view own submitted reports" on public.user_reports;
create policy "Users can view own submitted reports"
  on public.user_reports
  for select
  to authenticated
  using (auth.uid() = reporter_id);

-- 6. Storage bucket and RLS for user avatars
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'avatars',
  'avatars',
  true,
  5242880,
  array['image/jpeg', 'image/png', 'image/webp']
)
on conflict (id) do nothing;

drop policy if exists "Public avatar read access" on storage.objects;
create policy "Public avatar read access"
  on storage.objects
  for select
  using (bucket_id = 'avatars');

drop policy if exists "Users can upload own avatar" on storage.objects;
create policy "Users can upload own avatar"
  on storage.objects
  for insert
  to authenticated
  with check (
    bucket_id = 'avatars'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

drop policy if exists "Users can update own avatar" on storage.objects;
create policy "Users can update own avatar"
  on storage.objects
  for update
  to authenticated
  using (
    bucket_id = 'avatars'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

drop policy if exists "Users can delete own avatar" on storage.objects;
create policy "Users can delete own avatar"
  on storage.objects
  for delete
  to authenticated
  using (
    bucket_id = 'avatars'
    and (storage.foldername(name))[1] = auth.uid()::text
  );
