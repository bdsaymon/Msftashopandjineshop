
-- ============ AI workspace schema ============
create schema if not exists ai_workspace;
grant usage on schema ai_workspace to authenticated, service_role;

create table if not exists ai_workspace.chats (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  title text not null default 'New chat',
  provider text,
  model text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
grant select, insert, update, delete on ai_workspace.chats to authenticated;
grant all on ai_workspace.chats to service_role;
alter table ai_workspace.chats enable row level security;
drop policy if exists "chats own" on ai_workspace.chats;
create policy "chats own" on ai_workspace.chats for all
  using (auth.uid() = user_id or public.is_super_admin(auth.uid()))
  with check (auth.uid() = user_id or public.is_super_admin(auth.uid()));

create table if not exists ai_workspace.messages (
  id uuid primary key default gen_random_uuid(),
  chat_id uuid not null references ai_workspace.chats(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null check (role in ('user','assistant','system','tool')),
  parts jsonb not null default '[]'::jsonb,
  provider text,
  model text,
  created_at timestamptz not null default now()
);
create index if not exists messages_chat_idx on ai_workspace.messages(chat_id, created_at);
grant select, insert, update, delete on ai_workspace.messages to authenticated;
grant all on ai_workspace.messages to service_role;
alter table ai_workspace.messages enable row level security;
drop policy if exists "messages own" on ai_workspace.messages;
create policy "messages own" on ai_workspace.messages for all
  using (auth.uid() = user_id or public.is_super_admin(auth.uid()))
  with check (auth.uid() = user_id or public.is_super_admin(auth.uid()));

create table if not exists ai_workspace.files (
  id uuid primary key default gen_random_uuid(),
  chat_id uuid references ai_workspace.chats(id) on delete cascade,
  message_id uuid references ai_workspace.messages(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  bucket text not null default 'ai-chat-uploads',
  path text not null,
  filename text not null,
  mime_type text,
  size_bytes bigint,
  created_at timestamptz not null default now()
);
grant select, insert, update, delete on ai_workspace.files to authenticated;
grant all on ai_workspace.files to service_role;
alter table ai_workspace.files enable row level security;
drop policy if exists "files own" on ai_workspace.files;
create policy "files own" on ai_workspace.files for all
  using (auth.uid() = user_id or public.is_super_admin(auth.uid()))
  with check (auth.uid() = user_id or public.is_super_admin(auth.uid()));

create table if not exists ai_workspace.storage_cleanup_queue (
  id bigserial primary key,
  bucket text not null,
  path text not null,
  queued_at timestamptz not null default now(),
  processed_at timestamptz
);
grant select, insert, update, delete on ai_workspace.storage_cleanup_queue to service_role;
alter table ai_workspace.storage_cleanup_queue enable row level security;

-- Trigger: when a file row is deleted, queue its storage object for cleanup
create or replace function ai_workspace.queue_file_cleanup()
returns trigger language plpgsql security definer set search_path=ai_workspace,public as $$
begin
  insert into ai_workspace.storage_cleanup_queue(bucket, path)
  values (OLD.bucket, OLD.path);
  return OLD;
end$$;
drop trigger if exists trg_queue_file_cleanup on ai_workspace.files;
create trigger trg_queue_file_cleanup after delete on ai_workspace.files
  for each row execute function ai_workspace.queue_file_cleanup();

-- ============ Storage RLS for ai-chat-uploads ============
drop policy if exists "ai-chat-uploads own read" on storage.objects;
create policy "ai-chat-uploads own read" on storage.objects for select
  using (bucket_id = 'ai-chat-uploads'
    and (auth.uid()::text = (storage.foldername(name))[1] or public.is_super_admin(auth.uid())));

drop policy if exists "ai-chat-uploads own write" on storage.objects;
create policy "ai-chat-uploads own write" on storage.objects for insert
  with check (bucket_id = 'ai-chat-uploads'
    and auth.uid()::text = (storage.foldername(name))[1]);

drop policy if exists "ai-chat-uploads own delete" on storage.objects;
create policy "ai-chat-uploads own delete" on storage.objects for delete
  using (bucket_id = 'ai-chat-uploads'
    and (auth.uid()::text = (storage.foldername(name))[1] or public.is_super_admin(auth.uid())));

drop policy if exists "ai-chat-uploads own update" on storage.objects;
create policy "ai-chat-uploads own update" on storage.objects for update
  using (bucket_id = 'ai-chat-uploads'
    and (auth.uid()::text = (storage.foldername(name))[1] or public.is_super_admin(auth.uid())));

-- ============ Device ban system ============
create table if not exists public.admin_login_attempts (
  id bigserial primary key,
  device_id text not null,
  email text,
  ip text,
  ok boolean not null default false,
  created_at timestamptz not null default now()
);
create index if not exists admin_login_attempts_device_idx on public.admin_login_attempts(device_id, created_at desc);
grant select, insert on public.admin_login_attempts to anon, authenticated;
grant all on public.admin_login_attempts to service_role;
alter table public.admin_login_attempts enable row level security;
drop policy if exists "attempts insert anyone" on public.admin_login_attempts;
create policy "attempts insert anyone" on public.admin_login_attempts for insert with check (true);
drop policy if exists "attempts read own device" on public.admin_login_attempts;
create policy "attempts read own device" on public.admin_login_attempts for select using (true);

create table if not exists public.device_bans (
  id bigserial primary key,
  device_id text not null unique,
  reason text,
  banned_until timestamptz not null,
  created_at timestamptz not null default now()
);
grant select, insert, update on public.device_bans to anon, authenticated;
grant all on public.device_bans to service_role;
alter table public.device_bans enable row level security;
drop policy if exists "device_bans read all" on public.device_bans;
create policy "device_bans read all" on public.device_bans for select using (true);
drop policy if exists "device_bans insert" on public.device_bans;
create policy "device_bans insert" on public.device_bans for insert with check (true);
drop policy if exists "device_bans update" on public.device_bans;
create policy "device_bans update" on public.device_bans for update using (true);

-- Function: record admin login attempt + auto-ban on 5 failures within an hour
create or replace function public.record_admin_attempt(_device_id text, _email text, _ok boolean)
returns jsonb language plpgsql security definer set search_path=public as $$
declare
  fails int;
  ban_row public.device_bans%rowtype;
begin
  insert into public.admin_login_attempts(device_id, email, ok)
  values (_device_id, _email, _ok);

  if _ok then
    return jsonb_build_object('ok', true, 'banned', false);
  end if;

  select count(*) into fails from public.admin_login_attempts
   where device_id = _device_id and not ok
     and created_at > now() - interval '1 hour';

  if fails >= 5 then
    insert into public.device_bans(device_id, reason, banned_until)
    values (_device_id, 'Too many wrong admin login attempts', now() + interval '1 hour')
    on conflict (device_id) do update
      set banned_until = greatest(public.device_bans.banned_until, excluded.banned_until),
          reason = excluded.reason;
    select * into ban_row from public.device_bans where device_id = _device_id;
    return jsonb_build_object('ok', false, 'banned', true, 'banned_until', ban_row.banned_until);
  end if;

  return jsonb_build_object('ok', false, 'banned', false, 'fails', fails);
end$$;
grant execute on function public.record_admin_attempt(text, text, boolean) to anon, authenticated;

create or replace function public.check_device_ban(_device_id text)
returns jsonb language sql stable security definer set search_path=public as $$
  select case
    when b.banned_until is null or b.banned_until <= now() then jsonb_build_object('banned', false)
    else jsonb_build_object('banned', true, 'banned_until', b.banned_until, 'reason', b.reason)
  end
  from (select * from public.device_bans where device_id = _device_id limit 1) b
  right join (select 1) x on true;
$$;
grant execute on function public.check_device_ban(text) to anon, authenticated;
