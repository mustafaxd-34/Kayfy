-- Kayfy v2: delivery ticks, last seen, groups avatar, delete-for-me, starred, blocks, files/voice.

-- ---------- delivery / read stamps (always server time) ----------
alter table public.conversation_members
  add column if not exists last_delivered_at timestamptz not null default now();

grant update (last_delivered_at) on public.conversation_members to authenticated;

drop trigger if exists conversation_members_stamp_read on public.conversation_members;

create or replace function private.stamp_member_times()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.last_read_at is distinct from old.last_read_at then
    new.last_read_at := now();
    if new.last_delivered_at < new.last_read_at then
      new.last_delivered_at := new.last_read_at;
    end if;
  end if;
  if new.last_delivered_at is distinct from old.last_delivered_at then
    new.last_delivered_at := now();
  end if;
  return new;
end;
$$;

drop trigger if exists conversation_members_stamp_times on public.conversation_members;
create trigger conversation_members_stamp_times
before update on public.conversation_members
for each row execute function private.stamp_member_times();

-- ---------- last seen ----------
alter table public.profiles
  add column if not exists last_seen_at timestamptz,
  add column if not exists show_last_seen boolean not null default true;

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'profiles'
  ) then
    alter publication supabase_realtime add table public.profiles;
  end if;
end
$$;

-- ---------- group picture ----------
alter table public.conversations add column if not exists avatar_url text;

-- ---------- delete for me ----------
create table if not exists public.message_hidden (
  message_id uuid not null references public.messages(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade default auth.uid(),
  created_at timestamptz not null default now(),
  primary key (message_id, user_id)
);
alter table public.message_hidden enable row level security;

drop policy if exists "Users see own hidden messages" on public.message_hidden;
create policy "Users see own hidden messages"
on public.message_hidden for select to authenticated
using (user_id = (select auth.uid()));

drop policy if exists "Users hide messages for themselves" on public.message_hidden;
create policy "Users hide messages for themselves"
on public.message_hidden for insert to authenticated
with check (
  user_id = (select auth.uid())
  and exists (
    select 1 from public.messages m
    where m.id = message_id and private.is_conversation_member(m.conversation_id)
  )
);
grant select, insert on public.message_hidden to authenticated;

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'message_hidden'
  ) then
    alter publication supabase_realtime add table public.message_hidden;
  end if;
end
$$;

-- ---------- starred messages ----------
create table if not exists public.starred_messages (
  message_id uuid not null references public.messages(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade default auth.uid(),
  created_at timestamptz not null default now(),
  primary key (message_id, user_id)
);
alter table public.starred_messages enable row level security;

drop policy if exists "Users manage own stars" on public.starred_messages;
create policy "Users manage own stars"
on public.starred_messages for all to authenticated
using (user_id = (select auth.uid()))
with check (
  user_id = (select auth.uid())
  and exists (
    select 1 from public.messages m
    where m.id = message_id and private.is_conversation_member(m.conversation_id)
  )
);
grant select, insert, delete on public.starred_messages to authenticated;

-- ---------- blocking ----------
create table if not exists public.blocks (
  blocker_id uuid not null references auth.users(id) on delete cascade default auth.uid(),
  blocked_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (blocker_id, blocked_id),
  check (blocker_id <> blocked_id)
);
alter table public.blocks enable row level security;

drop policy if exists "Users manage own blocks" on public.blocks;
create policy "Users manage own blocks"
on public.blocks for all to authenticated
using (blocker_id = (select auth.uid()))
with check (blocker_id = (select auth.uid()));
grant select, insert, delete on public.blocks to authenticated;

-- true when the current user may NOT send here (a direct chat whose other member blocked them)
create or replace function private.is_blocked_in_conversation(_conversation_id uuid)
returns boolean
language sql stable security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.conversations c
    join public.conversation_members cm on cm.conversation_id = c.id
    join public.blocks b on b.blocker_id = cm.user_id and b.blocked_id = (select auth.uid())
    where c.id = _conversation_id and c.kind = 'direct' and cm.user_id <> (select auth.uid())
  );
$$;
revoke all on function private.is_blocked_in_conversation(uuid) from public, anon;
grant execute on function private.is_blocked_in_conversation(uuid) to authenticated;

drop policy if exists "Members can send messages as themselves" on public.messages;
create policy "Members can send messages as themselves"
on public.messages for insert to authenticated
with check (
  sender_id = (select auth.uid())
  and private.is_conversation_member(conversation_id)
  and not private.is_blocked_in_conversation(conversation_id)
);

-- ---------- files / voice / video in chat-media ----------
update storage.buckets
set file_size_limit = 52428800, allowed_mime_types = null
where id = 'chat-media';

-- ---------- push notification tokens ----------
create table if not exists public.device_tokens (
  token text primary key,
  user_id uuid not null references auth.users(id) on delete cascade default auth.uid(),
  platform text not null default 'android',
  updated_at timestamptz not null default now()
);
alter table public.device_tokens enable row level security;

drop policy if exists "Users manage own device tokens" on public.device_tokens;
create policy "Users manage own device tokens"
on public.device_tokens for all to authenticated
using (user_id = (select auth.uid()))
with check (user_id = (select auth.uid()));
grant select, insert, update, delete on public.device_tokens to authenticated;
