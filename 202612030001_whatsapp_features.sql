-- WhatsApp-style features: replies, reactions, read receipts, pin/mute/archive, image messages.

-- Per-member chat settings and read marker.
alter table public.conversation_members
  add column if not exists pinned boolean not null default false,
  add column if not exists muted boolean not null default false,
  add column if not exists archived boolean not null default false,
  add column if not exists last_read_at timestamptz not null default now();

-- Members may only change their own settings (never their role).
revoke update on public.conversation_members from authenticated;
grant update (pinned, muted, archived, last_read_at) on public.conversation_members to authenticated;

drop policy if exists "Members can update own membership" on public.conversation_members;
create policy "Members can update own membership"
on public.conversation_members for update to authenticated
using (user_id = (select auth.uid()))
with check (user_id = (select auth.uid()));

-- Always stamp read time on the server to avoid client clock skew.
create or replace function private.stamp_last_read()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.last_read_at := now();
  return new;
end;
$$;

drop trigger if exists conversation_members_stamp_read on public.conversation_members;
create trigger conversation_members_stamp_read
before update of last_read_at on public.conversation_members
for each row execute function private.stamp_last_read();

-- Replies.
alter table public.messages
  add column if not exists reply_to_id uuid references public.messages(id) on delete set null;

-- Reactions. A removed reaction is stored as an empty emoji (updates reach
-- realtime filters; deletes do not).
create table if not exists public.message_reactions (
  message_id uuid not null references public.messages(id) on delete cascade,
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  emoji text not null check (char_length(emoji) <= 16),
  updated_at timestamptz not null default now(),
  primary key (message_id, user_id)
);

alter table public.message_reactions enable row level security;

drop policy if exists "Members can view reactions" on public.message_reactions;
create policy "Members can view reactions"
on public.message_reactions for select to authenticated
using (private.is_conversation_member(conversation_id));

drop policy if exists "Members can add own reactions" on public.message_reactions;
create policy "Members can add own reactions"
on public.message_reactions for insert to authenticated
with check (
  user_id = (select auth.uid())
  and private.is_conversation_member(conversation_id)
  and exists (
    select 1 from public.messages m
    where m.id = message_id and m.conversation_id = message_reactions.conversation_id
  )
);

drop policy if exists "Members can change own reactions" on public.message_reactions;
create policy "Members can change own reactions"
on public.message_reactions for update to authenticated
using (user_id = (select auth.uid()))
with check (user_id = (select auth.uid()) and private.is_conversation_member(conversation_id));

grant select, insert, update on public.message_reactions to authenticated;

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'message_reactions'
  ) then
    alter publication supabase_realtime add table public.message_reactions;
  end if;
end
$$;

-- Private bucket for chat images. Paths look like <conversation_id>/<file>.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('chat-media', 'chat-media', false, 10485760, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do nothing;

drop policy if exists "Members read chat media" on storage.objects;
create policy "Members read chat media"
on storage.objects for select to authenticated
using (
  bucket_id = 'chat-media'
  and private.is_conversation_member(((storage.foldername(name))[1])::uuid)
);

drop policy if exists "Members upload chat media" on storage.objects;
create policy "Members upload chat media"
on storage.objects for insert to authenticated
with check (
  bucket_id = 'chat-media'
  and private.is_conversation_member(((storage.foldername(name))[1])::uuid)
);
