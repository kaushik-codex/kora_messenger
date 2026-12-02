-- Phase 6: ZEGOCLOUD Video Conferencing, 1:1 Calls, & Room Authorization

create table if not exists public.meetings (
  id uuid primary key default gen_random_uuid(),
  room_code text unique not null,
  host_id uuid not null references public.profiles(id) on delete cascade,
  title text not null default 'Instant Meeting'
    check (char_length(trim(title)) between 1 and 100),
  access_mode text not null default 'open_link'
    check (access_mode in ('open_link', 'invite_only', 'passcode')),
  passcode_hash text,
  status text not null default 'active'
    check (status in ('scheduled', 'active', 'ended')),
  max_participants int not null default 50
    check (max_participants between 2 and 100),
  starts_at timestamptz,
  ended_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists meetings_host_idx on public.meetings (host_id, created_at desc);
create index if not exists meetings_status_idx on public.meetings (status);

drop trigger if exists trg_meetings_updated_at on public.meetings;
create trigger trg_meetings_updated_at
  before update on public.meetings
  for each row execute function public.set_updated_at();

create table if not exists public.meeting_participants (
  meeting_id uuid not null references public.meetings(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  role text not null default 'participant'
    check (role in ('host', 'cohost', 'participant')),
  invite_status text not null default 'admitted'
    check (invite_status in ('invited', 'admitted', 'waiting', 'kicked', 'left')),
  joined_at timestamptz,
  left_at timestamptz,
  primary key (meeting_id, user_id)
);

create index if not exists meeting_participants_user_idx
  on public.meeting_participants (user_id, meeting_id);

create table if not exists public.connection_records (
  id uuid primary key default gen_random_uuid(),
  call_type text not null check (call_type in ('audio', 'video', 'meeting')),
  conversation_id uuid references public.conversations(id) on delete set null,
  meeting_id uuid references public.meetings(id) on delete set null,
  room_id text not null,
  caller_id uuid not null references public.profiles(id) on delete cascade,
  callee_id uuid references public.profiles(id) on delete cascade,
  status text not null default 'ringing'
    check (status in ('ringing', 'accepted', 'rejected', 'missed', 'ended', 'failed')),
  started_at timestamptz not null default now(),
  answered_at timestamptz,
  ended_at timestamptz
);

create index if not exists connection_records_caller_idx
  on public.connection_records (caller_id, started_at desc);
create index if not exists connection_records_callee_idx
  on public.connection_records (callee_id, started_at desc);

create or replace function public.is_meeting_participant(
  p_meeting_id uuid,
  p_user_id uuid
)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.meetings m
    left join public.meeting_participants mp
      on mp.meeting_id = m.id and mp.user_id = p_user_id
    where m.id = p_meeting_id
      and (m.host_id = p_user_id or mp.user_id is not null)
  );
$$;

-- Create a meeting room with unique room_code and host record
create or replace function public.create_meeting(
  p_title text default 'Instant Meeting',
  p_access_mode text default 'open_link',
  p_invited_user_ids uuid[] default '{}'
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_title text := coalesce(nullif(trim(p_title), ''), 'Instant Meeting');
  v_room_code text;
  v_meeting_id uuid;
  v_invitee uuid;
begin
  if v_uid is null then
    raise exception 'Authentication required.' using errcode = '42501';
  end if;

  if p_access_mode not in ('open_link', 'invite_only', 'passcode') then
    raise exception 'Invalid access mode.' using errcode = '22023';
  end if;

  v_room_code := 'kora-' || substr(replace(gen_random_uuid()::text, '-', ''), 1, 10);

  insert into public.meetings (room_code, host_id, title, access_mode, status)
  values (v_room_code, v_uid, left(v_title, 100), p_access_mode, 'active')
  returning id into v_meeting_id;

  insert into public.meeting_participants (meeting_id, user_id, role, invite_status)
  values (v_meeting_id, v_uid, 'host', 'admitted');

  if p_invited_user_ids is not null then
    foreach v_invitee in array p_invited_user_ids loop
      if v_invitee is not null
         and v_invitee <> v_uid
         and not public.is_blocked_between(v_uid, v_invitee) then
        insert into public.meeting_participants (meeting_id, user_id, role, invite_status)
        values (v_meeting_id, v_invitee, 'participant', 'invited')
        on conflict (meeting_id, user_id) do nothing;
      end if;
    end loop;
  end if;

  return jsonb_build_object(
    'id', v_meeting_id,
    'room_code', v_room_code,
    'host_id', v_uid,
    'title', left(v_title, 100),
    'access_mode', p_access_mode,
    'status', 'active',
    'created_at', now()
  );
end;
$$;

revoke all on function public.create_meeting(text, text, uuid[]) from public;
grant execute on function public.create_meeting(text, text, uuid[]) to authenticated;

-- Preview meeting metadata + authorization check without leaking private meetings
create or replace function public.get_meeting_preview(p_room_code text)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_meeting record;
  v_participant record;
  v_can_join boolean := false;
  v_reason text := null;
  v_host_username text;
begin
  if v_uid is null then
    raise exception 'Authentication required.' using errcode = '42501';
  end if;

  select * into v_meeting
  from public.meetings
  where room_code = trim(p_room_code);

  if not found then
    return jsonb_build_object(
      'exists', false,
      'can_join', false,
      'reason', 'Meeting room not found.'
    );
  end if;

  select * into v_participant
  from public.meeting_participants
  where meeting_id = v_meeting.id and user_id = v_uid;

  select username into v_host_username
  from public.profiles
  where id = v_meeting.host_id;

  if v_meeting.status = 'ended' then
    v_can_join := false;
    v_reason := 'This meeting has ended.';
  elsif public.is_blocked_between(v_uid, v_meeting.host_id) then
    v_can_join := false;
    v_reason := 'You do not have permission to join this meeting.';
  elsif v_participant.invite_status = 'kicked' then
    v_can_join := false;
    v_reason := 'You were removed from this meeting by the host.';
  elsif v_meeting.host_id = v_uid then
    v_can_join := true;
  elsif v_meeting.access_mode = 'invite_only' and v_participant.user_id is null then
    v_can_join := false;
    v_reason := 'This meeting is invite-only. Ask the host for an invitation.';
  else
    v_can_join := true;
  end if;

  return jsonb_build_object(
    'exists', true,
    'id', v_meeting.id,
    'room_code', v_meeting.room_code,
    'host_id', v_meeting.host_id,
    'host_username', v_host_username,
    'title', case
      when v_can_join or v_meeting.access_mode = 'open_link' then v_meeting.title
      else 'Restricted Meeting'
    end,
    'access_mode', v_meeting.access_mode,
    'status', v_meeting.status,
    'is_host', v_meeting.host_id = v_uid,
    'can_join', v_can_join,
    'reason', v_reason
  );
end;
$$;

revoke all on function public.get_meeting_preview(text) from public;
grant execute on function public.get_meeting_preview(text) to authenticated;

-- End meeting for all participants (host only)
create or replace function public.end_meeting_for_all(p_meeting_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'Authentication required.' using errcode = '42501';
  end if;

  update public.meetings
  set status = 'ended',
      ended_at = now()
  where id = p_meeting_id
    and host_id = v_uid
    and status <> 'ended';

  if not found then
    raise exception 'Only the host can end this meeting.' using errcode = '42501';
  end if;
end;
$$;

revoke all on function public.end_meeting_for_all(uuid) from public;
grant execute on function public.end_meeting_for_all(uuid) to authenticated;

-- Remove/kick participant from meeting (host only)
create or replace function public.remove_meeting_participant(
  p_meeting_id uuid,
  p_target_user_id uuid
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_host_id uuid;
begin
  if v_uid is null then
    raise exception 'Authentication required.' using errcode = '42501';
  end if;

  select host_id into v_host_id
  from public.meetings
  where id = p_meeting_id;

  if v_host_id is null or v_host_id <> v_uid then
    raise exception 'Only the host can remove participants.' using errcode = '42501';
  end if;

  if p_target_user_id = v_uid then
    raise exception 'Host cannot remove themselves.' using errcode = '22023';
  end if;

  insert into public.meeting_participants (meeting_id, user_id, role, invite_status, left_at)
  values (p_meeting_id, p_target_user_id, 'participant', 'kicked', now())
  on conflict (meeting_id, user_id) do update
    set invite_status = 'kicked',
        left_at = now();
end;
$$;

revoke all on function public.remove_meeting_participant(uuid, uuid) from public;
grant execute on function public.remove_meeting_participant(uuid, uuid) to authenticated;

-- Start a 1:1 call record
create or replace function public.start_direct_call(
  p_conversation_id uuid,
  p_callee_id uuid,
  p_call_type text default 'video'
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_call_id uuid;
  v_room_id text;
begin
  if v_uid is null then
    raise exception 'Authentication required.' using errcode = '42501';
  end if;

  if p_call_type not in ('audio', 'video') then
    raise exception 'Invalid call type.' using errcode = '22023';
  end if;

  if p_callee_id = v_uid or public.is_blocked_between(v_uid, p_callee_id) then
    raise exception 'Cannot call this user.' using errcode = '42501';
  end if;

  if p_conversation_id is not null
     and not public.is_conversation_member(p_conversation_id, v_uid) then
    raise exception 'Access denied.' using errcode = '42501';
  end if;

  v_room_id := 'call-' || substr(replace(gen_random_uuid()::text, '-', ''), 1, 12);

  insert into public.connection_records (
    call_type, conversation_id, room_id, caller_id, callee_id, status
  )
  values (
    p_call_type, p_conversation_id, v_room_id, v_uid, p_callee_id, 'ringing'
  )
  returning id into v_call_id;

  return jsonb_build_object(
    'id', v_call_id,
    'call_type', p_call_type,
    'conversation_id', p_conversation_id,
    'room_id', v_room_id,
    'caller_id', v_uid,
    'callee_id', p_callee_id,
    'status', 'ringing',
    'started_at', now()
  );
end;
$$;

revoke all on function public.start_direct_call(uuid, uuid, text) from public;
grant execute on function public.start_direct_call(uuid, uuid, text) to authenticated;

-- Update 1:1 call state (accept/reject/end/missed/failed)
create or replace function public.update_call_status(
  p_call_id uuid,
  p_status text
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'Authentication required.' using errcode = '42501';
  end if;

  if p_status not in ('accepted', 'rejected', 'missed', 'ended', 'failed') then
    raise exception 'Invalid call status.' using errcode = '22023';
  end if;

  update public.connection_records
  set status = p_status,
      answered_at = case
        when p_status = 'accepted' and answered_at is null then now()
        else answered_at
      end,
      ended_at = case
        when p_status in ('rejected', 'missed', 'ended', 'failed') then now()
        else ended_at
      end
  where id = p_call_id
    and (caller_id = v_uid or callee_id = v_uid);
end;
$$;

revoke all on function public.update_call_status(uuid, text) from public;
grant execute on function public.update_call_status(uuid, text) to authenticated;

-- RLS & explicit GRANTs
alter table public.meetings enable row level security;
alter table public.meeting_participants enable row level security;
alter table public.connection_records enable row level security;

revoke all on table public.meetings from anon, authenticated;
grant select on table public.meetings to authenticated;

revoke all on table public.meeting_participants from anon, authenticated;
grant select on table public.meeting_participants to authenticated;

revoke all on table public.connection_records from anon, authenticated;
grant select on table public.connection_records to authenticated;

drop policy if exists "Users can view accessible meetings" on public.meetings;
create policy "Users can view accessible meetings"
  on public.meetings
  for select
  to authenticated
  using (
    host_id = auth.uid()
    or public.is_meeting_participant(id, auth.uid())
  );

drop policy if exists "Participants can view meeting roster" on public.meeting_participants;
create policy "Participants can view meeting roster"
  on public.meeting_participants
  for select
  to authenticated
  using (public.is_meeting_participant(meeting_id, auth.uid()));

drop policy if exists "Call participants can view connection records" on public.connection_records;
create policy "Call participants can view connection records"
  on public.connection_records
  for select
  to authenticated
  using (caller_id = auth.uid() or callee_id = auth.uid());

-- Enable Realtime on meetings, meeting_participants, and connection_records
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'meetings'
  ) then
    alter publication supabase_realtime add table public.meetings;
  end if;

  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'meeting_participants'
  ) then
    alter publication supabase_realtime add table public.meeting_participants;
  end if;

  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'connection_records'
  ) then
    alter publication supabase_realtime add table public.connection_records;
  end if;
end;
$$;
