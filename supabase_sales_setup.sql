-- Sawary dashboard: المبيعات والتحصيلات كجداول (شغّله مرة واحدة في Supabase > SQL Editor؛ آمن لو اتشغل تاني)
-- بعده: الداشبورد > الإعدادات > «⬆️ رفع المبيعات والتحصيلات للسيرفر (أول مرة)» (بعد وضع التعديل بالباسورد).

create table if not exists public.sales_units (
  seq int primary key,
  unit_code text, building text, model text, client text, client_id text,
  area numeric, price_per_m numeric, unit_price numeric, maintenance numeric, total_due numeric,
  booking_val numeric, installment_years numeric, is_cash boolean default false,
  contract_date date, year int, month int, status text, source text, view text,
  down_payment_pct numeric, delivery_date date
);
create table if not exists public.sales_garages (
  seq int primary key,
  building text, unit_code text, type text, client text, date date, year int, month int,
  total_price numeric, maintenance numeric, status text, source text, model text,
  area numeric, price_per_m numeric
);
create table if not exists public.pay_records (
  seq int primary key,
  unit_code text, garage_code text, year int, type text, date date, amount numeric,
  client text, pay_method text, bank text, pay_status text, collect_date date,
  delay_days numeric, penalty numeric, is_ok boolean default false
);
create table if not exists public.rev_meta (kind text primary key, updated bigint not null default 0);

-- عمود تاريخ آخر قسط (لحساب سنوات التقسيط)
alter table public.sales_units add column if not exists last_inst_date date;

alter table public.sales_units   enable row level security;
alter table public.sales_garages enable row level security;
alter table public.pay_records   enable row level security;
alter table public.rev_meta      enable row level security;

drop policy if exists sales_units_read on public.sales_units;
drop policy if exists sales_garages_read on public.sales_garages;
drop policy if exists pay_records_read on public.pay_records;
drop policy if exists rev_meta_read on public.rev_meta;
create policy sales_units_read   on public.sales_units   for select to anon using (true);
create policy sales_garages_read on public.sales_garages for select to anon using (true);
create policy pay_records_read   on public.pay_records   for select to anon using (true);
create policy rev_meta_read      on public.rev_meta      for select to anon using (true);

grant usage on schema public to anon;
revoke insert, update, delete on public.sales_units, public.sales_garages, public.pay_records, public.rev_meta from anon;
grant select on public.sales_units, public.sales_garages, public.pay_records, public.rev_meta to anon;

-- الكتابة من الدالة دي بس (نفس باسورد التعديل). p_kind: units | garages | pay
-- p_wipe=true بيمسح الجدول قبل الإدخال (أول دفعة)، والدفعات بعدها بتتضاف.
create or replace function public.save_rev(p_pw text, p_kind text, p_rows jsonb, p_wipe boolean default false)
returns int language plpgsql security definer set search_path = public as $$
declare n int := 0;
begin
  if p_pw is distinct from '2000' then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if p_kind = 'units' then
    if p_wipe then delete from public.sales_units where true; end if;
    insert into public.sales_units select * from jsonb_populate_recordset(null::public.sales_units, coalesce(p_rows,'[]'::jsonb));
  elsif p_kind = 'garages' then
    if p_wipe then delete from public.sales_garages where true; end if;
    insert into public.sales_garages select * from jsonb_populate_recordset(null::public.sales_garages, coalesce(p_rows,'[]'::jsonb));
  elsif p_kind = 'pay' then
    if p_wipe then delete from public.pay_records where true; end if;
    insert into public.pay_records select * from jsonb_populate_recordset(null::public.pay_records, coalesce(p_rows,'[]'::jsonb));
  else
    raise exception 'bad kind';
  end if;
  get diagnostics n = row_count;
  insert into public.rev_meta (kind, updated) values (p_kind, (extract(epoch from clock_timestamp()) * 1000)::bigint)
  on conflict (kind) do update set updated = excluded.updated;
  return n;
end $$;

revoke all on function public.save_rev(text, text, jsonb, boolean) from public;
grant execute on function public.save_rev(text, text, jsonb, boolean) to anon;

-- تعديل/إضافة/حذف صف واحد (بيستخدمه تعديل المبيعات من الداشبورد). p_kind: units | garages
create or replace function public.save_rev_row(p_pw text, p_kind text, p_seq int, p_row jsonb, p_delete boolean default false)
returns void language plpgsql security definer set search_path = public as $$
begin
  if p_pw is distinct from '2000' then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if p_kind = 'units' then
    delete from public.sales_units where seq = p_seq;
    if not p_delete then
      insert into public.sales_units select * from jsonb_populate_recordset(null::public.sales_units, jsonb_build_array(p_row));
    end if;
  elsif p_kind = 'garages' then
    delete from public.sales_garages where seq = p_seq;
    if not p_delete then
      insert into public.sales_garages select * from jsonb_populate_recordset(null::public.sales_garages, jsonb_build_array(p_row));
    end if;
  else
    raise exception 'bad kind';
  end if;
  insert into public.rev_meta (kind, updated) values (p_kind, (extract(epoch from clock_timestamp()) * 1000)::bigint)
  on conflict (kind) do update set updated = excluded.updated;
end $$;

revoke all on function public.save_rev_row(text, text, int, jsonb, boolean) from public;
grant execute on function public.save_rev_row(text, text, int, jsonb, boolean) to anon;
