create table if not exists public.products (
 id uuid primary key default gen_random_uuid(),
 name text not null,
 price text not null,
 category text not null,
 image_url text not null,
 sort_order integer not null default 1,
 is_active boolean not null default true,
 created_at timestamptz not null default now()
);
alter table public.products enable row level security;
drop policy if exists "Public can read active products" on public.products;
create policy "Public can read active products" on public.products for select to anon, authenticated using (is_active = true);
drop policy if exists "Admins can read all products" on public.products;
create policy "Admins can read all products" on public.products for select to authenticated using (exists(select 1 from public.app_admins a where a.user_id=auth.uid()));
drop policy if exists "Admins can insert products" on public.products;
create policy "Admins can insert products" on public.products for insert to authenticated with check (exists(select 1 from public.app_admins a where a.user_id=auth.uid()));
drop policy if exists "Admins can update products" on public.products;
create policy "Admins can update products" on public.products for update to authenticated using (exists(select 1 from public.app_admins a where a.user_id=auth.uid())) with check (exists(select 1 from public.app_admins a where a.user_id=auth.uid()));
drop policy if exists "Admins can delete products" on public.products;
create policy "Admins can delete products" on public.products for delete to authenticated using (exists(select 1 from public.app_admins a where a.user_id=auth.uid()));
