-- MORYA AGENCY PRO: secure order tracking foundation
-- Run this file in Supabase SQL Editor for the NEW Morya Agency Pro project.
-- Admins must be added manually by the project owner to public.app_admins.
create extension if not exists pgcrypto;

create table if not exists public.app_admins (
  user_id uuid primary key references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);

create table if not exists public.customer_profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  full_name text,
  phone text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.orders (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null references auth.users(id),
  fulfillment_method text not null check (fulfillment_method in ('home_delivery','shop_pickup')),
  status text not null default 'ORDER_PLACED'
    check (status in ('ORDER_PLACED','ORDER_CONFIRMED','PACKED','OUT_FOR_DELIVERY','READY_FOR_PICKUP','DELIVERED','PICKED_UP','CANCELLED')),
  total_amount numeric(12,2) not null default 0 check (total_amount >= 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  completed_at timestamptz,
  check (
    (fulfillment_method='home_delivery' and status not in ('READY_FOR_PICKUP','PICKED_UP')) or
    (fulfillment_method='shop_pickup' and status not in ('OUT_FOR_DELIVERY','DELIVERED'))
  )
);

create table if not exists public.order_status_history (
  id bigint generated always as identity primary key,
  order_id uuid not null references public.orders(id) on delete restrict,
  previous_status text,
  new_status text not null,
  actor_id uuid references auth.users(id),
  note text,
  created_at timestamptz not null default now()
);

create index if not exists orders_customer_created_idx on public.orders(customer_id, created_at desc);
create index if not exists order_history_order_idx on public.order_status_history(order_id, created_at);

create or replace function public.is_morya_admin()
returns boolean language sql stable security definer
set search_path = public
as $$ select exists(select 1 from public.app_admins where user_id = auth.uid()); $$;

alter table public.app_admins enable row level security;
alter table public.customer_profiles enable row level security;
alter table public.orders enable row level security;
alter table public.order_status_history enable row level security;

drop policy if exists "admins can read admin list" on public.app_admins;
create policy "admins can read admin list" on public.app_admins for select to authenticated using (public.is_morya_admin());

drop policy if exists "customers read own profile" on public.customer_profiles;
create policy "customers read own profile" on public.customer_profiles for select to authenticated using (user_id = auth.uid() or public.is_morya_admin());
drop policy if exists "customers insert own profile" on public.customer_profiles;
create policy "customers insert own profile" on public.customer_profiles for insert to authenticated with check (user_id = auth.uid());
drop policy if exists "customers update own profile" on public.customer_profiles;
create policy "customers update own profile" on public.customer_profiles for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());

drop policy if exists "customers read own orders admins read all" on public.orders;
create policy "customers read own orders admins read all" on public.orders for select to authenticated using (customer_id = auth.uid() or public.is_morya_admin());
drop policy if exists "admins read status history" on public.order_status_history;
create policy "admins read status history" on public.order_status_history for select to authenticated using (public.is_morya_admin());
drop policy if exists "customers read own status history" on public.order_status_history;
create policy "customers read own status history" on public.order_status_history for select to authenticated using (
  exists(select 1 from public.orders o where o.id = order_id and o.customer_id = auth.uid())
);

-- No direct client UPDATE policy exists for orders/history. Status changes must use this RPC.
create or replace function public.admin_advance_order_status(p_order_id uuid, p_new_status text, p_note text default null)
returns public.orders
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order public.orders;
  v_expected text;
begin
  if auth.uid() is null or not public.is_morya_admin() then
    raise exception 'Admin access required' using errcode = '42501';
  end if;

  select * into v_order from public.orders where id = p_order_id for update;
  if not found then raise exception 'Order not found'; end if;

  if v_order.status in ('DELIVERED','PICKED_UP','CANCELLED') then
    raise exception 'Terminal order status is locked';
  end if;

  if v_order.status = 'ORDER_PLACED' then v_expected := 'ORDER_CONFIRMED';
  elsif v_order.status = 'ORDER_CONFIRMED' then v_expected := 'PACKED';
  elsif v_order.status = 'PACKED' and v_order.fulfillment_method = 'home_delivery' then v_expected := 'OUT_FOR_DELIVERY';
  elsif v_order.status = 'PACKED' and v_order.fulfillment_method = 'shop_pickup' then v_expected := 'READY_FOR_PICKUP';
  elsif v_order.status = 'OUT_FOR_DELIVERY' and v_order.fulfillment_method = 'home_delivery' then v_expected := 'DELIVERED';
  elsif v_order.status = 'READY_FOR_PICKUP' and v_order.fulfillment_method = 'shop_pickup' then v_expected := 'PICKED_UP';
  else raise exception 'Invalid current order state';
  end if;

  if p_new_status <> v_expected then
    raise exception 'Invalid transition: expected %', v_expected;
  end if;

  update public.orders
  set status = p_new_status,
      updated_at = now(),
      completed_at = case when p_new_status in ('DELIVERED','PICKED_UP') then now() else completed_at end
  where id = p_order_id
  returning * into v_order;

  insert into public.order_status_history(order_id, previous_status, new_status, actor_id, note)
  values (p_order_id, case when p_new_status='ORDER_CONFIRMED' then 'ORDER_PLACED'
                           when p_new_status='PACKED' then 'ORDER_CONFIRMED'
                           when p_new_status in ('OUT_FOR_DELIVERY','READY_FOR_PICKUP') then 'PACKED'
                           when p_new_status='DELIVERED' then 'OUT_FOR_DELIVERY'
                           when p_new_status='PICKED_UP' then 'READY_FOR_PICKUP' end,
          p_new_status, auth.uid(), p_note);
  return v_order;
end;
$$;

grant execute on function public.admin_advance_order_status(uuid,text,text) to authenticated;
grant select on public.orders, public.order_status_history, public.customer_profiles, public.app_admins to authenticated;
grant insert, update on public.customer_profiles to authenticated;

-- Record initial order state in immutable history whenever an order is inserted.
create or replace function public.log_new_morya_order()
returns trigger language plpgsql security definer set search_path=public
as $$
begin
  insert into public.order_status_history(order_id, previous_status, new_status, actor_id, note)
  values (new.id, null, new.status, auth.uid(), 'Order created');
  return new;
end;
$$;
drop trigger if exists morya_order_created_history on public.orders;
create trigger morya_order_created_history after insert on public.orders
for each row execute function public.log_new_morya_order();

-- History is append-only: no UPDATE/DELETE policies are provided.
