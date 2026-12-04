-- Creating a chat did `insert ... returning id`. The SELECT policy only allowed
-- members, and the creator is not a member until the next insert, so RLS blocked it.
drop policy if exists "Members can view their conversations" on public.conversations;
create policy "Members can view their conversations"
on public.conversations for select to authenticated
using (
  created_by = (select auth.uid())
  or private.is_conversation_member(id)
);
