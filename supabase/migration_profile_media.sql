-- Guest profile photos and cover images. Safe to run more than once.
alter table public.profiles add column if not exists avatar_url text;
alter table public.profiles add column if not exists banner_url text;

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values(
 'casa-mia-profile-media',
 'casa-mia-profile-media',
 true,
 8388608,
 array['image/jpeg','image/png','image/webp']
)
on conflict(id) do update set
 public=excluded.public,
 file_size_limit=excluded.file_size_limit,
 allowed_mime_types=excluded.allowed_mime_types;

drop policy if exists "public reads Casa Mia profile media" on storage.objects;
drop policy if exists "guests upload own Casa Mia profile media" on storage.objects;
drop policy if exists "guests update own Casa Mia profile media" on storage.objects;
create policy "public reads Casa Mia profile media"
 on storage.objects for select
 using(bucket_id='casa-mia-profile-media');
create policy "guests upload own Casa Mia profile media"
 on storage.objects for insert to authenticated
 with check(bucket_id='casa-mia-profile-media' and (storage.foldername(name))[1]=auth.uid()::text);
create policy "guests update own Casa Mia profile media"
 on storage.objects for update to authenticated
 using(bucket_id='casa-mia-profile-media' and (storage.foldername(name))[1]=auth.uid()::text)
 with check(bucket_id='casa-mia-profile-media' and (storage.foldername(name))[1]=auth.uid()::text);
