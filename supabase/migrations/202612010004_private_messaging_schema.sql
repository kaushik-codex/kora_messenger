-- Phase 4: Real-Time Private Messaging, Read Receipts, Reactions, Attachments, & Privacy RPCs

-- 1. Core messaging tables
create table if not exists public.conversations (
  id uuid primary key default gen_random_uuid(),
  type text not null check (type in ('direct', 'group')),
  direct_key text unique,
  title text,
  avatar_url text,
  created_by uuid not null references public.profiles(id) on delete cascade,
  last_message_id uuid,
  last_message_preview text,
  last_message_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists conversations_last_message_at_idx
  on public.conversations (last_message_at desc nulls last);

drop trigger if exists trg_conversations_updated_at on public.conversations;
create trigger trg_conversations_updated_at
  before update on public.conversations
  for each row execute function public.set_updated_at();

create table if not exists public.conversation_members (
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  role text not null default 'member' check (role in ('owner', 'admin', 'member')),
  joined_at timestamptz not null default now(),
  last_read_message_id uuid,
  last_read_at timestamptz,
  muted_until timestamptz,
  primary key (conversation_id, user_id)
);

create index if not exists conversation_members_user_idx
  on public.conversation_members (user_id, conversation_id);

create table if not exists public.messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  sender_id uuid not null references public.profiles(id) on delete cascade,
  reply_to_message_id uuid references public.messages(id) on delete set null,
  type text not null default 'text'
    check (type in ('text', 'image', 'file', 'meeting_invite', 'system')),
  body text not null default '',
  metadata jsonb not null default '{}'::jsonb,
  deleted_at timestamptz,
  edited_at timestamptz,
  created_at timestamptz not null default now()
);

create index if not exists messages_conversation_created_idx
  on public.messages (conversation_id, created_at desc);

create table if not exists public.attachments (
  id uuid primary key default gen_random_uuid(),
  message_id uuid not null references public.messages(id) on delete cascade,
  bucket_path text not null,
  mime_type text not null,
  file_name text not null,
  size_bytes bigint not null check (size_bytes >= 0),
  width int,
  height int,
  created_at timestamptz not null default now()
);

create index if not exists attachments_message_idx
  on public.attachments (message_id);

create table if not exists public.message_reactions (
  message_id uuid not null references public.messages(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  emoji text not null check (char_length(emoji) between 1 and 16),
  created_at timestamptz not null default now(),
  primary key (message_id, user_id, emoji)
);

create index if not exists message_reactions_message_idx
  on public.message_reactions (message_id);

-- 2. Conversation summary & sender read-cursor triggers
create or replace function public.handle_message_inserted()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_preview text;
begin
  v_preview := case
    when new.deleted_at is not null then 'Message deleted'
    when new.type = 'image' then coalesce(nullif(trim(new.body), ''), 'Photo')
    when new.type = 'file' then coalesce(nullif(trim(new.body), ''), 'File attachment')
    when new.type = 'meeting_invite' then 'Meeting invitation'
    else left(new.body, 140)
  end;

  update public.conversations
  set last_message_id = new.id,
      last_message_preview = v_preview,
      last_message_at = new.created_at
  where id = new.conversation_id;

  update public.conversation_members
  set last_read_message_id = new.id,
      last_read_at = new.created_at
  where conversation_id = new.conversation_id
    and user_id = new.sender_id;

  return new;
end;
$$;

drop trigger if exists trg_messages_after_insert on public.messages;
create trigger trg_messages_after_insert
  after insert on public.messages
  for each row execute function public.handle_message_inserted();

create or replace function public.handle_message_updated()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.deleted_at is not null and old.deleted_at is null then
    update public.conversations
    set last_message_preview = 'Message deleted'
    where id = new.conversation_id
      and last_message_id = new.id;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_messages_after_update on public.messages;
create trigger trg_messages_after_update
  after update on public.messages
  for each row execute function public.handle_message_updated();

-- 3. Recursion-free STABLE RLS helper functions
create or replace function public.is_conversation_member(
  p_conversation_id uuid,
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
    from public.conversation_members cm
    where cm.conversation_id = p_conversation_id
      and cm.user_id = p_user_id
  );
$$;

create or replace function public.can_send_in_conversation(
  p_conversation_id uuid,
  p_user_id uuid
)
returns boolean
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_type text;
  v_peer_id uuid;
begin
  if not public.is_conversation_member(p_conversation_id, p_user_id) then
    return false;
  end if;

  select c.type into v_type
  from public.conversations c
  where c.id = p_conversation_id;

  if v_type = 'direct' then
    select cm.user_id into v_peer_id
    from public.conversation_members cm
    where cm.conversation_id = p_conversation_id
      and cm.user_id <> p_user_id
    limit 1;

    if v_peer_id is not null and public.is_blocked_between(p_user_id, v_peer_id) then
      return false;
    end if;
  end if;

  return true;
end;
$$;

-- 4. RPCs for atomic 1:1 creation, conversation summaries, read receipts, and soft deletion
create or replace function public.get_or_create_direct_conversation(p_peer_id uuid)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_key text;
  v_conv_id uuid;
begin
  if v_uid is null then
    raise exception 'Authentication required.' using errcode = '42501';
  end if;

  if p_peer_id is null or p_peer_id = v_uid then
    raise exception 'Invalid recipient.' using errcode = '22023';
  end if;

  if public.is_blocked_between(v_uid, p_peer_id) then
    raise exception 'Cannot message a blocked user.' using errcode = '42501';
  end if;

  v_key := least(v_uid::text, p_peer_id::text) || ':' || greatest(v_uid::text, p_peer_id::text);

  select id into v_conv_id
  from public.conversations
  where direct_key = v_key;

  if v_conv_id is null then
    insert into public.conversations (type, direct_key, created_by)
    values ('direct', v_key, v_uid)
    on conflict (direct_key) do nothing
    returning id into v_conv_id;

    if v_conv_id is null then
      select id into v_conv_id
      from public.conversations
      where direct_key = v_key;
    end if;
  end if;

  insert into public.conversation_members (conversation_id, user_id, role)
  values
    (v_conv_id, v_uid, 'member'),
    (v_conv_id, p_peer_id, 'member')
  on conflict (conversation_id, user_id) do nothing;

  return v_conv_id;
end;
$$;

revoke all on function public.get_or_create_direct_conversation(uuid) from public;
grant execute on function public.get_or_create_direct_conversation(uuid) to authenticated;

create or replace function public.get_my_conversations()
returns table (
  conversation_id uuid,
  conversation_type text,
  title text,
  avatar_url text,
  last_message_id uuid,
  last_message_preview text,
  last_message_at timestamptz,
  my_last_read_at timestamptz,
  peer_id uuid,
  peer_username text,
  peer_display_name text,
  peer_avatar_url text,
  peer_last_seen_at timestamptz,
  peer_last_read_at timestamptz,
  unread_count bigint
)
language sql
stable
security definer
set search_path = public
as $$
  select
    c.id as conversation_id,
    c.type as conversation_type,
    c.title,
    c.avatar_url,
    c.last_message_id,
    c.last_message_preview,
    c.last_message_at,
    me.last_read_at as my_last_read_at,
    peer_member.user_id as peer_id,
    peer_profile.username as peer_username,
    peer_profile.display_name as peer_display_name,
    peer_profile.avatar_url as peer_avatar_url,
    case
      when coalesce(peer_settings.last_seen_visibility, 'everyone') = 'nobody' then null
      else peer_profile.last_seen_at
    end as peer_last_seen_at,
    case
      when coalesce(peer_settings.read_receipts_enabled, true)
       and coalesce(my_settings.read_receipts_enabled, true)
        then peer_member.last_read_at
      else null
    end as peer_last_read_at,
    (
      select count(*)
      from public.messages m
      where m.conversation_id = c.id
        and m.sender_id <> auth.uid()
        and m.deleted_at is null
        and (me.last_read_at is null or m.created_at > me.last_read_at)
    ) as unread_count
  from public.conversation_members me
  join public.conversations c on c.id = me.conversation_id
  left join public.user_settings my_settings on my_settings.user_id = auth.uid()
  left join lateral (
    select cm.user_id, cm.last_read_at
    from public.conversation_members cm
    where cm.conversation_id = c.id
      and c.type = 'direct'
      and cm.user_id <> auth.uid()
    limit 1
  ) peer_member on true
  left join public.profiles peer_profile on peer_profile.id = peer_member.user_id
  left join public.user_settings peer_settings on peer_settings.user_id = peer_member.user_id
  where me.user_id = auth.uid()
  order by coalesce(c.last_message_at, c.created_at) desc;
$$;

revoke all on function public.get_my_conversations() from public;
grant execute on function public.get_my_conversations() to authenticated;

create or replace function public.mark_conversation_read(
  p_conversation_id uuid,
  p_message_id uuid default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_read_at timestamptz := now();
begin
  if v_uid is null then
    raise exception 'Authentication required.' using errcode = '42501';
  end if;

  if not public.is_conversation_member(p_conversation_id, v_uid) then
    raise exception 'Access denied.' using errcode = '42501';
  end if;

  if p_message_id is not null then
    select m.created_at into v_read_at
    from public.messages m
    where m.id = p_message_id
      and m.conversation_id = p_conversation_id;
    v_read_at := coalesce(v_read_at, now());
  end if;

  update public.conversation_members
  set last_read_at = greatest(coalesce(last_read_at, '-infinity'::timestamptz), v_read_at),
      last_read_message_id = coalesce(p_message_id, last_read_message_id)
  where conversation_id = p_conversation_id
    and user_id = v_uid;
end;
$$;

revoke all on function public.mark_conversation_read(uuid, uuid) from public;
grant execute on function public.mark_conversation_read(uuid, uuid) to authenticated;

create or replace function public.soft_delete_message(p_message_id uuid)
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

  update public.messages
  set deleted_at = now(),
      body = '',
      metadata = '{}'::jsonb
  where id = p_message_id
    and sender_id = v_uid
    and deleted_at is null;

  if not found then
    raise exception 'Message not found or not authorized.' using errcode = '42501';
  end if;
end;
$$;

revoke all on function public.soft_delete_message(uuid) from public;
grant execute on function public.soft_delete_message(uuid) to authenticated;

-- 5. Row Level Security & explicit table GRANTs
alter table public.conversations enable row level security;
alter table public.conversation_members enable row level security;
alter table public.messages enable row level security;
alter table public.attachments enable row level security;
alter table public.message_reactions enable row level security;

revoke all on table public.conversations from anon, authenticated;
grant select on table public.conversations to authenticated;

revoke all on table public.conversation_members from anon, authenticated;
grant select on table public.conversation_members to authenticated;

revoke all on table public.messages from anon, authenticated;
grant select, insert, update on table public.messages to authenticated;

revoke all on table public.attachments from anon, authenticated;
grant select, insert on table public.attachments to authenticated;

revoke all on table public.message_reactions from anon, authenticated;
grant select, insert, delete on table public.message_reactions to authenticated;

drop policy if exists "Members can view conversations" on public.conversations;
create policy "Members can view conversations"
  on public.conversations
  for select
  to authenticated
  using (public.is_conversation_member(id, auth.uid()));

drop policy if exists "Members can view conversation memberships" on public.conversation_members;
create policy "Members can view conversation memberships"
  on public.conversation_members
  for select
  to authenticated
  using (public.is_conversation_member(conversation_id, auth.uid()));

drop policy if exists "Members can read messages" on public.messages;
create policy "Members can read messages"
  on public.messages
  for select
  to authenticated
  using (public.is_conversation_member(conversation_id, auth.uid()));

drop policy if exists "Authorized members can send messages" on public.messages;
create policy "Authorized members can send messages"
  on public.messages
  for insert
  to authenticated
  with check (
    sender_id = auth.uid()
    and public.can_send_in_conversation(conversation_id, auth.uid())
  );

drop policy if exists "Senders can edit or soft-delete own messages" on public.messages;
create policy "Senders can edit or soft-delete own messages"
  on public.messages
  for update
  to authenticated
  using (sender_id = auth.uid())
  with check (sender_id = auth.uid());

drop policy if exists "Members can view attachments" on public.attachments;
create policy "Members can view attachments"
  on public.attachments
  for select
  to authenticated
  using (
    exists (
      select 1
      from public.messages m
      where m.id = attachments.message_id
        and public.is_conversation_member(m.conversation_id, auth.uid())
    )
  );

drop policy if exists "Senders can attach files to own messages" on public.attachments;
create policy "Senders can attach files to own messages"
  on public.attachments
  for insert
  to authenticated
  with check (
    exists (
      select 1
      from public.messages m
      where m.id = attachments.message_id
        and m.sender_id = auth.uid()
        and public.can_send_in_conversation(m.conversation_id, auth.uid())
    )
  );

drop policy if exists "Members can view reactions" on public.message_reactions;
create policy "Members can view reactions"
  on public.message_reactions
  for select
  to authenticated
  using (
    exists (
      select 1
      from public.messages m
      where m.id = message_reactions.message_id
        and public.is_conversation_member(m.conversation_id, auth.uid())
    )
  );

drop policy if exists "Members can add own reactions" on public.message_reactions;
create policy "Members can add own reactions"
  on public.message_reactions
  for insert
  to authenticated
  with check (
    user_id = auth.uid()
    and exists (
      select 1
      from public.messages m
      where m.id = message_reactions.message_id
        and m.deleted_at is null
        and public.is_conversation_member(m.conversation_id, auth.uid())
    )
  );

drop policy if exists "Users can remove own reactions" on public.message_reactions;
create policy "Users can remove own reactions"
  on public.message_reactions
  for delete
  to authenticated
  using (user_id = auth.uid());

-- 6. Private Storage bucket for chat attachments (object path: <conversation_id>/<message_id>/<filename>)
insert into storage.buckets (id, name, public, file_size_limit)
values ('chat-attachments', 'chat-attachments', false, 26214400)
on conflict (id) do nothing;

drop policy if exists "Conversation members can read attachments" on storage.objects;
create policy "Conversation members can read attachments"
  on storage.objects
  for select
  to authenticated
  using (
    bucket_id = 'chat-attachments'
    and (storage.foldername(name))[1] ~* '^[0-9a-f-]{36}$'
    and public.is_conversation_member(
      ((storage.foldername(name))[1])::uuid,
      auth.uid()
    )
  );

drop policy if exists "Conversation members can upload attachments" on storage.objects;
create policy "Conversation members can upload attachments"
  on storage.objects
  for insert
  to authenticated
  with check (
    bucket_id = 'chat-attachments'
    and (storage.foldername(name))[1] ~* '^[0-9a-f-]{36}$'
    and public.can_send_in_conversation(
      ((storage.foldername(name))[1])::uuid,
      auth.uid()
    )
  );

-- 7. Enable Supabase Realtime publication on messaging tables
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'conversations'
  ) then
    alter publication supabase_realtime add table public.conversations;
  end if;

  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'conversation_members'
  ) then
    alter publication supabase_realtime add table public.conversation_members;
  end if;

  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'messages'
  ) then
    alter publication supabase_realtime add table public.messages;
  end if;

  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'message_reactions'
  ) then
    alter publication supabase_realtime add table public.message_reactions;
  end if;
end;
$$;
