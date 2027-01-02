-- MORYA AGENCY PRO: email/password customer registration and unique mobile claim
-- Run once in Supabase SQL Editor after deploying the updated app.
create unique index if not exists customer_profiles_phone_unique
on public.customer_profiles(phone)
where phone is not null and phone <> '';

create or replace function public.create_morya_customer_profile()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_phone text;
begin
  v_phone := nullif(new.raw_user_meta_data->>'phone','');
  insert into public.customer_profiles(user_id, full_name, phone)
  values (new.id, nullif(new.raw_user_meta_data->>'full_name',''), v_phone)
  on conflict (user_id) do update
    set full_name = excluded.full_name,
        phone = coalesce(public.customer_profiles.phone, excluded.phone),
        updated_at = now();
  return new;
end;
$$;

drop trigger if exists morya_customer_profile_after_signup on auth.users;
create trigger morya_customer_profile_after_signup
after insert on auth.users
for each row execute function public.create_morya_customer_profile();
