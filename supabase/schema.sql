-- Casa Mia initial schema. Run in Supabase SQL Editor as project owner.
create extension if not exists pgcrypto;
create extension if not exists btree_gist;
do $$ begin create type public.app_role as enum ('guest','admin'); exception when duplicate_object then null; end $$;
do $$ begin create type public.reservation_state as enum ('Pending','Confirmed','Checked-In','Checked-Out','Cancelled'); exception when duplicate_object then null; end $$;
do $$ begin create type public.payment_state as enum ('Unpaid','Pending Payment','Paid','Refunded'); exception when duplicate_object then null; end $$;
create table if not exists public.profiles(
 id uuid primary key references auth.users(id) on delete cascade,
 full_name text not null default '', nickname text not null default '', email text not null unique,
 phone_number text, address text, role public.app_role not null default 'guest',
 created_at timestamptz not null default now()
);
alter table public.profiles add column if not exists nickname text not null default '';
alter table public.profiles add column if not exists phone_number text;
alter table public.profiles add column if not exists address text;
alter table public.profiles add column if not exists avatar_url text;
alter table public.profiles add column if not exists banner_url text;
create table if not exists public.room_categories(
 id uuid primary key default gen_random_uuid(), name text not null unique,
 description text not null default '', price_per_night numeric(10,2) not null check(price_per_night>=0),
 max_occupancy int not null check(max_occupancy between 1 and 20), amenities text[] not null default '{}',
 image_url text, active boolean not null default true, sort_order int not null default 0
);
create table if not exists public.rooms(
 id uuid primary key default gen_random_uuid(), room_number text not null unique,
 category_id uuid not null references public.room_categories(id),
 availability_status text not null default 'Available' check(availability_status in ('Available','Maintenance','Inactive')),
 created_at timestamptz not null default now()
);
create table if not exists public.room_unavailability(
 id uuid primary key default gen_random_uuid(),
 room_id uuid not null references public.rooms(id) on delete cascade,
 start_date date not null,
 end_date date not null,
 reason text not null check(reason in ('Maintenance','Unavailable')),
 note text not null default '',
 created_by uuid references public.profiles(id),
 created_at timestamptz not null default now(),
 check(end_date>start_date)
);
create index if not exists room_unavailability_dates_idx on public.room_unavailability(room_id,start_date,end_date);
create table if not exists public.reservations(
 id uuid primary key default gen_random_uuid(), reservation_reference text not null unique,
 guest_id uuid not null references public.profiles(id), room_id uuid not null references public.rooms(id),
 guest_name text not null, arrival_date date not null, arrival_time time not null default '15:00', departure_date date not null, departure_time time not null default '11:00', special_requests text not null default '',
 number_of_guests int not null check(number_of_guests>0), total_nights int not null check(total_nights>0),
 total_amount numeric(12,2) not null check(total_amount>=0), payment_method text not null check(payment_method in ('Cash','GCash (simulated)','Maya (simulated)','Credit card (simulated)')),
 reservation_status public.reservation_state not null default 'Pending', payment_status public.payment_state not null default 'Unpaid',
 created_at timestamptz not null default now(), check(departure_date>arrival_date)
);
alter table public.reservations add column if not exists arrival_time time not null default '15:00';
alter table public.reservations add column if not exists departure_time time not null default '11:00';
alter table public.reservations add column if not exists special_requests text not null default '';
-- PostgreSQL exclusion constraint makes confirmed / occupied dates conflict-safe, including concurrent writes.
-- Use a new name so a leftover index named reservation_no_overlap from an earlier partial run cannot block setup.
do $$ begin
 if not exists(
  select 1 from pg_constraint
  where conrelid='public.reservations'::regclass
   and conname in ('reservation_no_overlap','reservations_room_date_overlap_excl')
   and contype='x'
 ) then
  alter table public.reservations add constraint reservations_room_date_overlap_excl exclude using gist
   (room_id with =, daterange(arrival_date,departure_date,'[)') with &&)
   where (reservation_status in ('Confirmed','Checked-In'));
 end if;
exception when duplicate_object or duplicate_table then null; end $$;
create index if not exists reservations_guest_idx on public.reservations(guest_id,created_at desc);
create index if not exists reservations_dates_idx on public.reservations(arrival_date,departure_date);
create table if not exists public.payments(
 id uuid primary key default gen_random_uuid(), reservation_id uuid not null references public.reservations(id) on delete cascade,
 transaction_reference text not null unique, payment_method text not null, amount numeric(12,2) not null check(amount>=0),
 payment_status public.payment_state not null default 'Unpaid', payment_date timestamptz, created_at timestamptz not null default now()
);
create table if not exists public.conversations(
 id uuid primary key default gen_random_uuid(), guest_id uuid not null references public.profiles(id) on delete cascade,
 created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create unique index if not exists one_conversation_per_guest on public.conversations(guest_id);
create table if not exists public.messages(
 id uuid primary key default gen_random_uuid(), conversation_id uuid not null references public.conversations(id) on delete cascade,
 sender_id uuid not null references public.profiles(id), message_content text not null check(length(trim(message_content)) between 1 and 4000),
 is_read boolean not null default false, created_at timestamptz not null default now()
);
create index if not exists messages_conversation_idx on public.messages(conversation_id,created_at);
create table if not exists public.notifications(
 id uuid primary key default gen_random_uuid(), user_id uuid not null references public.profiles(id) on delete cascade,
 title text not null, message text not null, is_read boolean not null default false, created_at timestamptz not null default now()
);
create or replace function public.is_admin() returns boolean language sql stable security definer set search_path=public as $$
 select exists(select 1 from public.profiles where id=auth.uid() and role='admin')
$$;
revoke all on function public.is_admin() from public; grant execute on function public.is_admin() to authenticated;
create or replace function public.on_signup() returns trigger language plpgsql security definer set search_path=public as $$
 begin insert into public.profiles(id,full_name,nickname,email,role) values(new.id,coalesce(new.raw_user_meta_data->>'full_name',''),coalesce(new.raw_user_meta_data->>'nickname',''),new.email,'guest'); return new; end $$;
drop trigger if exists auth_user_profile on auth.users;
create trigger auth_user_profile after insert on auth.users for each row execute function public.on_signup();
create or replace function public.create_reservation(p_category_id uuid,p_arrival date,p_departure date,p_arrival_time time,p_departure_time time,p_guests int,p_payment_method text,p_guest_name text,p_special_requests text default '')
returns jsonb language plpgsql security definer set search_path=public as $$
declare v_room public.rooms; v_price numeric; v_max int; v_nights int; v_id uuid; v_ref text; v_pay public.payment_state;
begin
 if auth.uid() is null then raise exception 'Sign in is required.'; end if;
 if p_arrival < current_date or p_departure <= p_arrival then raise exception 'Invalid dates.'; end if;
 if p_payment_method not in ('Cash','GCash (simulated)','Maya (simulated)','Credit card (simulated)') then raise exception 'Unsupported payment method.'; end if;
 select price_per_night,max_occupancy into v_price,v_max from public.room_categories where id=p_category_id and active;
 if not found then raise exception 'Room category is unavailable.'; end if;
 if p_guests<1 or p_guests>v_max then raise exception 'Guest count exceeds room capacity.'; end if;
 v_nights:=p_departure-p_arrival; v_pay:=case when p_payment_method='Cash' then 'Unpaid'::public.payment_state else 'Pending Payment'::public.payment_state end;
 -- Serialize room selection for the same category/date pair, then select an actually vacant room.
 perform pg_advisory_xact_lock(hashtextextended(p_category_id::text||p_arrival::text||p_departure::text,0));
 select rm.* into v_room from public.rooms rm where rm.category_id=p_category_id and rm.availability_status='Available'
 and not exists(select 1 from public.reservations r where r.room_id=rm.id and r.reservation_status in ('Pending','Confirmed','Checked-In') and daterange(r.arrival_date,r.departure_date,'[)') && daterange(p_arrival,p_departure,'[)'))
 and not exists(select 1 from public.room_unavailability u where u.room_id=rm.id and daterange(u.start_date,u.end_date,'[)') && daterange(p_arrival,p_departure,'[)'))
 order by rm.room_number for update skip locked limit 1;
 if not found then raise exception 'No room is available for those dates.'; end if;
 v_ref:='CM-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,10));
 insert into public.reservations(reservation_reference,guest_id,room_id,guest_name,arrival_date,arrival_time,departure_date,departure_time,special_requests,number_of_guests,total_nights,total_amount,payment_method,payment_status)
 values(v_ref,auth.uid(),v_room.id,p_guest_name,p_arrival,p_arrival_time,p_departure,p_departure_time,left(coalesce(p_special_requests,''),1000),p_guests,v_nights,v_price*v_nights,p_payment_method,v_pay) returning id into v_id;
 insert into public.notifications(user_id,title,message) values(auth.uid(),'Reservation received','Your reservation '||v_ref||' is pending hotel confirmation.');
 return jsonb_build_object('reservation_id',v_id,'reservation_reference',v_ref);
end $$;
revoke all on function public.create_reservation(uuid,date,date,time,time,int,text,text,text) from public; grant execute on function public.create_reservation(uuid,date,date,time,time,int,text,text,text) to authenticated;
create or replace function public.notify_reservation_approval() returns trigger language plpgsql security definer set search_path=public as $$
begin
 if old.reservation_status='Pending' and new.reservation_status='Confirmed' then
  insert into public.notifications(user_id,title,message) values(new.guest_id,'Reservation confirmed','Management approved reservation '||new.reservation_reference||'.');
 elsif old.reservation_status='Pending' and new.reservation_status='Cancelled' then
  insert into public.notifications(user_id,title,message) values(new.guest_id,'Reservation update','Management could not approve reservation '||new.reservation_reference||'. Please contact the hotel if you need help.');
 end if;
 return new;
end $$;
drop trigger if exists reservation_approval_notification on public.reservations;
create trigger reservation_approval_notification after update of reservation_status on public.reservations for each row execute function public.notify_reservation_approval();
