create table if not exists public.orders (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references auth.users(id) on delete cascade,
 customer_name text not null, customer_email text not null, customer_phone text,
 fulfillment text not null check(fulfillment in ('delivery','pickup')),
 delivery_address text, total_amount numeric(12,2) not null default 0,
 items jsonb not null default '[]'::jsonb,
 status text not null default 'ORDER_PLACED' check(status in ('ORDER_PLACED','ORDER_CONFIRMED','PACKED','OUT_FOR_DELIVERY','READY_FOR_PICKUP','DELIVERED','PICKED_UP')),
 created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table if not exists public.order_status_history(id bigint generated always as identity primary key,order_id uuid not null references public.orders(id) on delete cascade,status text not null,changed_by uuid references auth.users(id),created_at timestamptz not null default now());
create index if not exists orders_user_created_idx on public.orders(user_id,created_at desc);
alter table public.orders enable row level security;
alter table public.order_status_history enable row level security;
drop policy if exists orders_read_owner_admin on public.orders;
create policy orders_read_owner_admin on public.orders for select to authenticated using(user_id=auth.uid() or exists(select 1 from public.app_admins where user_id=auth.uid()));
drop policy if exists orders_insert_owner on public.orders;
create policy orders_insert_owner on public.orders for insert to authenticated with check(user_id=auth.uid() and status='ORDER_PLACED');
drop policy if exists orders_admin_update on public.orders;
create policy orders_admin_update on public.orders for update to authenticated using(exists(select 1 from public.app_admins where user_id=auth.uid())) with check(exists(select 1 from public.app_admins where user_id=auth.uid()));
drop policy if exists order_history_read on public.order_status_history;
create policy order_history_read on public.order_status_history for select to authenticated using(exists(select 1 from public.orders o where o.id=order_id and (o.user_id=auth.uid() or exists(select 1 from public.app_admins a where a.user_id=auth.uid()))));
create or replace function public.order_status_guard() returns trigger language plpgsql security definer set search_path=public as $$
declare nxt text;
begin
 if new.status is distinct from old.status then
  if old.status in ('DELIVERED','PICKED_UP') then raise exception 'Completed orders cannot be changed'; end if;
  if old.status='ORDER_PLACED' then nxt='ORDER_CONFIRMED';
  elsif old.status='ORDER_CONFIRMED' then nxt='PACKED';
  elsif old.status='PACKED' and old.fulfillment='delivery' then nxt='OUT_FOR_DELIVERY';
  elsif old.status='PACKED' and old.fulfillment='pickup' then nxt='READY_FOR_PICKUP';
  elsif old.status='OUT_FOR_DELIVERY' then nxt='DELIVERED';
  elsif old.status='READY_FOR_PICKUP' then nxt='PICKED_UP';
  else raise exception 'Invalid status transition'; end if;
  if new.status<>nxt then raise exception 'Next allowed status is %',nxt; end if;
  new.updated_at=now();
  insert into public.order_status_history(order_id,status,changed_by) values(old.id,new.status,auth.uid());
 end if;
 return new;
end $$;
drop trigger if exists order_status_guard_trigger on public.orders;
create trigger order_status_guard_trigger before update of status on public.orders for each row execute function public.order_status_guard();
create or replace function public.order_created_log() returns trigger language plpgsql security definer set search_path=public as $$
begin insert into public.order_status_history(order_id,status,changed_by) values(new.id,'ORDER_PLACED',new.user_id); return new; end $$;
drop trigger if exists order_created_log_trigger on public.orders;
create trigger order_created_log_trigger after insert on public.orders for each row execute function public.order_created_log();