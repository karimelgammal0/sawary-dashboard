-- Sawary dashboard: المدفوعات (التدفقات النقدية الصادرة) كجدول (شغّله مرة واحدة في Supabase > SQL Editor؛ آمن لو اتشغل تاني)
-- بعده: ارفع ملف المدفوعات مرة واحدة من الداشبورد > الإعدادات (بعد فتح وضع التعديل)، وبعدها كل الإضافة والتعديل من تبويب إدارة البيانات > مدفوعات.

create table if not exists public.cost_out (
  seq int primary key,
  rec jsonb not null            -- الصف كامل بنفس أعمدة الإكسل (التاريخ، مركز تكلفة 1/2، المصروف، المورد/المقاول، نوع المصروف، الشركة، القيمة ...)
);
create table if not exists public.rev_meta (kind text primary key, updated bigint not null default 0);

alter table public.cost_out enable row level security;
alter table public.rev_meta enable row level security;
drop policy if exists cost_out_read on public.cost_out;
drop policy if exists rev_meta_read on public.rev_meta;
create policy cost_out_read on public.cost_out for select to anon using (true);
create policy rev_meta_read on public.rev_meta for select to anon using (true);

grant usage on schema public to anon;
revoke insert, update, delete on public.cost_out, public.rev_meta from anon;
grant select on public.cost_out, public.rev_meta to anon;

-- رفع دفعة صفوف (p_wipe=true بيمسح الجدول قبل أول دفعة)
create or replace function public.save_cost_out(p_pw text, p_rows jsonb, p_wipe boolean default false)
returns int language plpgsql security definer set search_path = public as $$
declare n int := 0;
begin
  if p_pw is distinct from '2000' then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if p_wipe then delete from public.cost_out where true; end if;
  insert into public.cost_out (seq, rec)
  select (x->>'seq')::int, x->'rec' from jsonb_array_elements(coalesce(p_rows,'[]'::jsonb)) x
  on conflict (seq) do update set rec = excluded.rec;
  get diagnostics n = row_count;
  insert into public.rev_meta (kind, updated) values ('cost_out', (extract(epoch from clock_timestamp()) * 1000)::bigint)
  on conflict (kind) do update set updated = excluded.updated;
  return n;
end $$;

-- تعديل / إضافة / حذف صف واحد
create or replace function public.save_cost_out_row(p_pw text, p_seq int, p_rec jsonb, p_delete boolean default false)
returns void language plpgsql security definer set search_path = public as $$
begin
  if p_pw is distinct from '2000' then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if p_delete then
    delete from public.cost_out where seq = p_seq;
  else
    insert into public.cost_out (seq, rec) values (p_seq, p_rec)
    on conflict (seq) do update set rec = excluded.rec;
  end if;
  insert into public.rev_meta (kind, updated) values ('cost_out', (extract(epoch from clock_timestamp()) * 1000)::bigint)
  on conflict (kind) do update set updated = excluded.updated;
end $$;

revoke all on function public.save_cost_out(text, jsonb, boolean) from public;
revoke all on function public.save_cost_out_row(text, int, jsonb, boolean) from public;
grant execute on function public.save_cost_out(text, jsonb, boolean) to anon;
grant execute on function public.save_cost_out_row(text, int, jsonb, boolean) to anon;
