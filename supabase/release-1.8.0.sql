-- ───────────── Pin, mute, archive (1.8.0) ─────────────
-- Each person's own choices for a chat, on their own membership row: a pinned
-- chat stays on top (newest pin first), a muted one sends no message
-- notifications, an archived one leaves the main list.

alter table public.conversation_members add column if not exists pinned_at timestamptz;
alter table public.conversation_members add column if not exists muted boolean not null default false;
alter table public.conversation_members add column if not exists archived boolean not null default false;

-- Only these three, and only on one's own row (members can't otherwise update theirs).
create or replace function public.set_chat_prefs(conv uuid, pin boolean default null, mute boolean default null, archive boolean default null)
returns void
language sql security definer set search_path = public as $$
  update conversation_members set
    pinned_at = case when pin is null then pinned_at when pin then now() else null end,
    muted = coalesce(mute, muted),
    archived = coalesce(archive, archived)
  where conversation_id = conv and user_id = auth.uid();
$$;

revoke execute on function public.set_chat_prefs(uuid, boolean, boolean, boolean) from anon, public;
grant execute on function public.set_chat_prefs(uuid, boolean, boolean, boolean) to authenticated;
