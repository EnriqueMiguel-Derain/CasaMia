-- Run once for an existing Casa Mia database to add date-based room blocks.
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
alter table public.room_unavailability enable row level security;
drop policy if exists "admins manage room unavailability" on public.room_unavailability;
create policy "admins manage room unavailability" on public.room_unavailability for all to authenticated using(public.is_admin()) with check(public.is_admin());
grant select,insert,update,delete on public.room_unavailability to authenticated;

-- Update secure room assignment to exclude individual room date blocks.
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
 perform pg_advisory_xact_lock(hashtextextended(p_category_id::text||p_arrival::text||p_departure::text,0));
 select rm.* into v_room from public.rooms rm where rm.category_id=p_category_id and rm.availability_status='Available'
 and not exists(select 1 from public.reservations r where r.room_id=rm.id and r.reservation_status in ('Pending','Confirmed','Checked-In') and daterange(r.arrival_date,r.departure_date,'[)') && daterange(p_arrival,p_departure,'[)'))
 and not exists(select 1 from public.room_unavailability u where u.room_id=rm.id and daterange(u.start_date,u.end_date,'[)') && daterange(p_arrival,p_departure,'[)'))
 order by rm.room_number for update skip locked limit 1;
 if not found then raise exception 'No room is available for those dates.'; end if;
 v_ref:='CM-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,10));
 insert into public.reservations(reservation_reference,guest_id,room_id,guest_name,arrival_date,arrival_time,departure_date,departure_time,special_requests,number_of_guests,total_nights,total_amount,payment_method,payment_status)
 values(v_ref,auth.uid(),v_room.id,p_guest_name,p_arrival,p_arrival_time,p_departure,p_departure_time,left(coalesce(p_special_requests,''),1000),p_guests,v_nights,v_price*v_nights,p_payment_method,v_pay) returning id into v_id;
 insert into public.notifications(user_id,title,message) values(auth.uid(),'Booking request submitted','Your booking '||v_ref||' is waiting for management approval.');
 return jsonb_build_object('reservation_id',v_id,'reservation_reference',v_ref);
end $$;
revoke all on function public.create_reservation(uuid,date,date,time,time,integer,text,text,text) from public;
grant execute on function public.create_reservation(uuid,date,date,time,time,integer,text,text,text) to authenticated;
