-- Phase 5: Group Messaging, Roles, Permissions, and Group Avatars

create or replace function public.is_group_admin(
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
    from public.conversations c
    join public.conversation_members cm on cm.conversation_id = c.id
    where c.id = p_conversation_id
      and c.type = 'group'
      and cm.user_id = p_user_id
      and cm.role in ('owner', 'admin')
  );
$$;

-- Create a group conversation with caller as owner + initial members
create or replace function public.create_group_conversation(
  p_title text,
  p_member_ids uuid[] default '{}'
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_title text := trim(coalesce(p_title, ''));
  v_conv_id uuid;
  v_member_id uuid;
begin
  if v_uid is null then
    raise exception 'Authentication required.' using errcode = '42501';
  end if;

  if char_length(v_title) < 2 or char_length(v_title) > 80 then
    raise exception 'Group name must be between 2 and 80 characters.' using errcode = '22023';
  end if;

  insert into public.conversations (type, title, created_by)
  values ('group', v_title, v_uid)
  returning id into v_conv_id;

  insert into public.conversation_members (conversation_id, user_id, role)
  values (v_conv_id, v_uid, 'owner');

  if p_member_ids is not null then
    foreach v_member_id in array p_member_ids loop
      if v_member_id is not null
         and v_member_id <> v_uid
         and not public.is_blocked_between(v_uid, v_member_id) then
        insert into public.conversation_members (conversation_id, user_id, role)
        values (v_conv_id, v_member_id, 'member')
        on conflict (conversation_id, user_id) do nothing;
      end if;
    end loop;
  end if;

  insert into public.messages (conversation_id, sender_id, type, body)
  values (v_conv_id, v_uid, 'system', 'Group "' || v_title || '" created');

  return v_conv_id;
end;
$$;

revoke all on function public.create_group_conversation(text, uuid[]) from public;
grant execute on function public.create_group_conversation(text, uuid[]) to authenticated;

-- Fetch group metadata and member list with roles
create or replace function public.get_group_details(p_conversation_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_result jsonb;
begin
  if v_uid is null then
    raise exception 'Authentication required.' using errcode = '42501';
  end if;

  if not public.is_conversation_member(p_conversation_id, v_uid) then
    raise exception 'Access denied.' using errcode = '42501';
  end if;

  select jsonb_build_object(
    'id', c.id,
    'title', coalesce(c.title, 'Group'),
    'avatar_url', c.avatar_url,
    'created_by', c.created_by,
    'my_role', (
      select cm_self.role
      from public.conversation_members cm_self
      where cm_self.conversation_id = c.id and cm_self.user_id = v_uid
    ),
    'members', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'user_id', cm.user_id,
          'username', p.username,
          'display_name', p.display_name,
          'avatar_url', p.avatar_url,
          'role', cm.role,
          'joined_at', cm.joined_at
        )
        order by
          case cm.role when 'owner' then 0 when 'admin' then 1 else 2 end,
          cm.joined_at asc
      )
      from public.conversation_members cm
      join public.profiles p on p.id = cm.user_id
      where cm.conversation_id = c.id
    ), '[]'::jsonb)
  ) into v_result
  from public.conversations c
  where c.id = p_conversation_id
    and c.type = 'group';

  if v_result is null then
    raise exception 'Group not found.' using errcode = 'P0002';
  end if;

  return v_result;
end;
$$;

revoke all on function public.get_group_details(uuid) from public;
grant execute on function public.get_group_details(uuid) to authenticated;

-- Update group title / avatar (owner & admins only)
create or replace function public.update_group_profile(
  p_conversation_id uuid,
  p_title text default null,
  p_avatar_url text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_clean_title text;
begin
  if v_uid is null or not public.is_group_admin(p_conversation_id, v_uid) then
    raise exception 'Only group admins can update group settings.' using errcode = '42501';
  end if;

  if p_title is not null then
    v_clean_title := trim(p_title);
    if char_length(v_clean_title) < 2 or char_length(v_clean_title) > 80 then
      raise exception 'Group name must be between 2 and 80 characters.' using errcode = '22023';
    end if;
  end if;

  update public.conversations
  set title = coalesce(v_clean_title, title),
      avatar_url = coalesce(p_avatar_url, avatar_url)
  where id = p_conversation_id
    and type = 'group';
end;
$$;

revoke all on function public.update_group_profile(uuid, text, text) from public;
grant execute on function public.update_group_profile(uuid, text, text) to authenticated;

-- Add members to a group (owner & admins only)
create or replace function public.add_group_members(
  p_conversation_id uuid,
  p_user_ids uuid[]
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_target uuid;
begin
  if v_uid is null or not public.is_group_admin(p_conversation_id, v_uid) then
    raise exception 'Only group admins can add members.' using errcode = '42501';
  end if;

  if p_user_ids is null then
    return;
  end if;

  foreach v_target in array p_user_ids loop
    if v_target is not null and not public.is_blocked_between(v_uid, v_target) then
      insert into public.conversation_members (conversation_id, user_id, role)
      values (p_conversation_id, v_target, 'member')
      on conflict (conversation_id, user_id) do nothing;
    end if;
  end loop;
end;
$$;

revoke all on function public.add_group_members(uuid, uuid[]) from public;
grant execute on function public.add_group_members(uuid, uuid[]) to authenticated;

-- Remove member (owner can remove admin/member; admin can remove member only)
create or replace function public.remove_group_member(
  p_conversation_id uuid,
  p_target_user_id uuid
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_actor_role text;
  v_target_role text;
begin
  if v_uid is null then
    raise exception 'Authentication required.' using errcode = '42501';
  end if;

  select role into v_actor_role
  from public.conversation_members
  where conversation_id = p_conversation_id and user_id = v_uid;

  select role into v_target_role
  from public.conversation_members
  where conversation_id = p_conversation_id and user_id = p_target_user_id;

  if v_actor_role not in ('owner', 'admin') then
    raise exception 'Only group admins can remove members.' using errcode = '42501';
  end if;

  if v_target_role is null then
    return;
  end if;

  if v_target_role = 'owner' then
    raise exception 'Group owner cannot be removed.' using errcode = '42501';
  end if;

  if v_actor_role = 'admin' and v_target_role = 'admin' then
    raise exception 'Only the group owner can remove another admin.' using errcode = '42501';
  end if;

  delete from public.conversation_members
  where conversation_id = p_conversation_id and user_id = p_target_user_id;
end;
$$;

revoke all on function public.remove_group_member(uuid, uuid) from public;
grant execute on function public.remove_group_member(uuid, uuid) to authenticated;

-- Promote / demote admin (owner only)
create or replace function public.set_group_member_role(
  p_conversation_id uuid,
  p_target_user_id uuid,
  p_role text
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_actor_role text;
begin
  if v_uid is null then
    raise exception 'Authentication required.' using errcode = '42501';
  end if;

  if p_role not in ('admin', 'member') then
    raise exception 'Invalid role.' using errcode = '22023';
  end if;

  select role into v_actor_role
  from public.conversation_members
  where conversation_id = p_conversation_id and user_id = v_uid;

  if v_actor_role <> 'owner' then
    raise exception 'Only the group owner can change member roles.' using errcode = '42501';
  end if;

  if p_target_user_id = v_uid then
    raise exception 'Owner role cannot be changed directly.' using errcode = '22023';
  end if;

  update public.conversation_members
  set role = p_role
  where conversation_id = p_conversation_id
    and user_id = p_target_user_id;
end;
$$;

revoke all on function public.set_group_member_role(uuid, uuid, text) from public;
grant execute on function public.set_group_member_role(uuid, uuid, text) to authenticated;

-- Leave group with automatic owner succession or empty-group cleanup
create or replace function public.leave_group(p_conversation_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_role text;
  v_next_owner uuid;
begin
  if v_uid is null then
    raise exception 'Authentication required.' using errcode = '42501';
  end if;

  select role into v_role
  from public.conversation_members
  where conversation_id = p_conversation_id and user_id = v_uid;

  if v_role is null then
    return;
  end if;

  delete from public.conversation_members
  where conversation_id = p_conversation_id and user_id = v_uid;

  if v_role = 'owner' then
    select user_id into v_next_owner
    from public.conversation_members
    where conversation_id = p_conversation_id
    order by case role when 'admin' then 0 else 1 end, joined_at asc
    limit 1;

    if v_next_owner is not null then
      update public.conversation_members
      set role = 'owner'
      where conversation_id = p_conversation_id and user_id = v_next_owner;
    end if;
  end if;

  if not exists (
    select 1 from public.conversation_members
    where conversation_id = p_conversation_id
  ) then
    delete from public.conversations where id = p_conversation_id and type = 'group';
  end if;
end;
$$;

revoke all on function public.leave_group(uuid) from public;
grant execute on function public.leave_group(uuid) to authenticated;

-- Allow group admins to upload/update group avatars under avatars/groups/<conversation_id>/...
drop policy if exists "Group admins can upload group avatar" on storage.objects;
create policy "Group admins can upload group avatar"
  on storage.objects
  for insert
  to authenticated
  with check (
    bucket_id = 'avatars'
    and (storage.foldername(name))[1] = 'groups'
    and (storage.foldername(name))[2] ~* '^[0-9a-f-]{36}$'
    and public.is_group_admin(
      ((storage.foldername(name))[2])::uuid,
      auth.uid()
    )
  );

drop policy if exists "Group admins can update group avatar" on storage.objects;
create policy "Group admins can update group avatar"
  on storage.objects
  for update
  to authenticated
  using (
    bucket_id = 'avatars'
    and (storage.foldername(name))[1] = 'groups'
    and (storage.foldername(name))[2] ~* '^[0-9a-f-]{36}$'
    and public.is_group_admin(
      ((storage.foldername(name))[2])::uuid,
      auth.uid()
    )
  );
