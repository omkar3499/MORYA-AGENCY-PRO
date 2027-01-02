-- Shared advertisement management for MORYA AGENCY PRO
create table if not exists public.advertisements (
 id uuid primary key default gen_random_uuid(),
 title text not null,
 image_url text not null,
 click_url text,
 is_active boolean not null default true,
 sort_order integer not null default 1,
 created_at timestamptz not null default now()
);
alter table public.advertisements enable row level security;
drop policy if exists "Public can view active advertisements" on public.advertisements;
create policy "Public can view active advertisements" on public.advertisements for select to anon, authenticated using (is_active = true);
drop policy if exists "Admins can manage advertisements" on public.advertisements;
create policy "Admins can manage advertisements" on public.advertisements for all to authenticated using (exists(select 1 from public.app_admins a where a.user_id=auth.uid())) with check (exists(select 1 from public.app_admins a where a.user_id=auth.uid()));
insert into storage.buckets (id,name,public,file_size_limit,allowed_mime_types)
values ('advertisements','advertisements',true,8388608,array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set public=true,file_size_limit=8388608,allowed_mime_types=array['image/jpeg','image/png','image/webp'];
drop policy if exists "Public can view advertisement images" on storage.objects;
create policy "Public can view advertisement images" on storage.objects for select to anon,authenticated using (bucket_id='advertisements');
drop policy if exists "Admins can upload advertisement images" on storage.objects;
create policy "Admins can upload advertisement images" on storage.objects for insert to authenticated with check (bucket_id='advertisements' and exists(select 1 from public.app_admins a where a.user_id=auth.uid()));
drop policy if exists "Admins can update advertisement images" on storage.objects;
create policy "Admins can update advertisement images" on storage.objects for update to authenticated using (bucket_id='advertisements' and exists(select 1 from public.app_admins a where a.user_id=auth.uid())) with check (bucket_id='advertisements' and exists(select 1 from public.app_admins a where a.user_id=auth.uid()));
drop policy if exists "Admins can delete advertisement images" on storage.objects;
create policy "Admins can delete advertisement images" on storage.objects for delete to authenticated using (bucket_id='advertisements' and exists(select 1 from public.app_admins a where a.user_id=auth.uid()));
