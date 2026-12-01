-- Fix 42501 permission denied errors on public tables for Supabase `authenticated` role.
-- RLS policies filter rows, while PostgreSQL table/column GRANTs control role access.

grant usage on schema public to authenticated;

-- Profiles: read public columns; restrict direct client updates away from username/cooldown columns
-- so @handle changes must go through the atomic `reserve_username` RPC.
revoke all on table public.profiles from anon, authenticated;
grant select on table public.profiles to authenticated;
grant insert (id, display_name, bio, avatar_url) on table public.profiles to authenticated;
grant update (display_name, bio, avatar_url, last_seen_at) on table public.profiles to authenticated;

-- User settings: owner-only read/insert/update (enforced by RLS)
revoke all on table public.user_settings from anon, authenticated;
grant select, insert, update on table public.user_settings to authenticated;

-- Username reservations: read own via RLS; mutations strictly via reserve_username() RPC
revoke all on table public.username_reservations from anon, authenticated;
grant select on table public.username_reservations to authenticated;

-- Blocked users & reports: scoped by RLS
revoke all on table public.blocked_users from anon, authenticated;
grant select, insert, delete on table public.blocked_users to authenticated;

revoke all on table public.user_reports from anon, authenticated;
grant select, insert on table public.user_reports to authenticated;
