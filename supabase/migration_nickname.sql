-- Run once to add nicknames to an existing Casa Mia database.
alter table public.profiles add column if not exists nickname text not null default '';
create or replace function public.on_signup() returns trigger language plpgsql security definer set search_path=public as $$
begin
 insert into public.profiles(id,full_name,nickname,email,role)
 values(new.id,coalesce(new.raw_user_meta_data->>'full_name',''),coalesce(new.raw_user_meta_data->>'nickname',''),new.email,'guest');
 return new;
end $$;
