-- Row-level security for all application tables.
alter table public.profiles enable row level security;
alter table public.room_categories enable row level security;
alter table public.rooms enable row level security;
alter table public.room_unavailability enable row level security;
alter table public.reservations enable row level security;
alter table public.payments enable row level security;
alter table public.conversations enable row level security;
alter table public.messages enable row level security;
alter table public.notifications enable row level security;
-- Make this script safe to rerun after a partial or successful earlier run.
drop policy if exists "profiles read self or admin" on public.profiles;
drop policy if exists "profile update self or admin" on public.profiles;
drop policy if exists "public categories read" on public.room_categories;
drop policy if exists "admins manage categories" on public.room_categories;
drop policy if exists "public rooms read" on public.rooms;
drop policy if exists "admins manage rooms" on public.rooms;
drop policy if exists "admins manage room unavailability" on public.room_unavailability;
drop policy if exists "guest reads own reservation admin reads all" on public.reservations;
drop policy if exists "admins update reservations" on public.reservations;
drop policy if exists "admins manage payments" on public.payments;
drop policy if exists "guest read own payment admin reads all" on public.payments;
drop policy if exists "participants read conversations" on public.conversations;
drop policy if exists "guest starts conversation" on public.conversations;
drop policy if exists "participants update conversations" on public.conversations;
drop policy if exists "participants read messages" on public.messages;
drop policy if exists "participants send messages" on public.messages;
drop policy if exists "participants mark messages read" on public.messages;
drop policy if exists "user reads own notifications" on public.notifications;
drop policy if exists "user updates own notification" on public.notifications;
create policy "profiles read self or admin" on public.profiles for select to authenticated using(id=auth.uid() or public.is_admin());
create policy "profile update self or admin" on public.profiles for update to authenticated using(id=auth.uid() or public.is_admin()) with check((id=auth.uid() and role='guest') or public.is_admin());
create policy "public categories read" on public.room_categories for select using(active or public.is_admin());
create policy "admins manage categories" on public.room_categories for all to authenticated using(public.is_admin()) with check(public.is_admin());
create policy "public rooms read" on public.rooms for select using(true);
create policy "admins manage rooms" on public.rooms for all to authenticated using(public.is_admin()) with check(public.is_admin());
create policy "admins manage room unavailability" on public.room_unavailability for all to authenticated using(public.is_admin()) with check(public.is_admin());
create policy "guest reads own reservation admin reads all" on public.reservations for select to authenticated using(guest_id=auth.uid() or public.is_admin());
create policy "admins update reservations" on public.reservations for update to authenticated using(public.is_admin()) with check(public.is_admin());
create policy "admins manage payments" on public.payments for all to authenticated using(public.is_admin()) with check(public.is_admin());
create policy "guest read own payment admin reads all" on public.payments for select to authenticated using(public.is_admin() or exists(select 1 from public.reservations r where r.id=reservation_id and r.guest_id=auth.uid()));
create policy "participants read conversations" on public.conversations for select to authenticated using(guest_id=auth.uid() or public.is_admin());
create policy "guest starts conversation" on public.conversations for insert to authenticated with check(guest_id=auth.uid());
create policy "participants update conversations" on public.conversations for update to authenticated using(guest_id=auth.uid() or public.is_admin()) with check(guest_id=auth.uid() or public.is_admin());
create policy "participants read messages" on public.messages for select to authenticated using(public.is_admin() or exists(select 1 from public.conversations c where c.id=conversation_id and c.guest_id=auth.uid()));
create policy "participants send messages" on public.messages for insert to authenticated with check(sender_id=auth.uid() and (public.is_admin() or exists(select 1 from public.conversations c where c.id=conversation_id and c.guest_id=auth.uid())));
create policy "participants mark messages read" on public.messages for update to authenticated using(public.is_admin() or exists(select 1 from public.conversations c where c.id=conversation_id and c.guest_id=auth.uid())) with check(public.is_admin() or exists(select 1 from public.conversations c where c.id=conversation_id and c.guest_id=auth.uid()));
create policy "user reads own notifications" on public.notifications for select to authenticated using(user_id=auth.uid() or public.is_admin());
create policy "user updates own notification" on public.notifications for update to authenticated using(user_id=auth.uid() or public.is_admin()) with check(user_id=auth.uid() or public.is_admin());
-- No direct inserts to reservations or payments: reservation creation is via the validated RPC.
grant select on public.room_categories,public.rooms to anon,authenticated;
grant select,update on public.profiles to authenticated;
grant select,update on public.reservations to authenticated;
grant select,insert,update on public.conversations,public.messages to authenticated;
grant select,update on public.notifications to authenticated;
grant select on public.payments to authenticated;
grant insert,update,delete on public.room_categories,public.rooms to authenticated;
grant select,insert,update,delete on public.room_unavailability to authenticated;
grant insert,update,delete on public.payments to authenticated;
-- Enable realtime on messaging and user-facing updates.
do $$
declare t text;
begin
 foreach t in array array['reservations','messages','notifications','room_categories'] loop
  if not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename=t) then
   execute format('alter publication supabase_realtime add table public.%I',t);
  end if;
 end loop;
end $$;
