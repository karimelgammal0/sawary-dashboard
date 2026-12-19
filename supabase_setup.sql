-- Sawary dashboard: classification storage (run once in Supabase > SQL Editor; safe to re-run)
create table if not exists public.cls_lines (
  k    text primary key,          -- line key: ent|group|description|occurrence
  cc   text,                      -- مركز التكلفة
  type text,                      -- نوع الأعمال
  an   text,                      -- تحليل الأعمال
  sub  text,                      -- البند الفرعي
  t    bigint not null default 0  -- last edit time (ms)
);
create index if not exists cls_lines_t_idx on public.cls_lines (t);

create table if not exists public.cls_cfg (
  id      int primary key,
  cfg     jsonb  not null default '{}'::jsonb,
  updated bigint not null default 0
);

alter table public.cls_lines enable row level security;
alter table public.cls_cfg   enable row level security;

-- القراءة مفتوحة للجميع، الكتابة مقفولة ومش متاحة إلا من خلال الدالة اللي بتتحقق من الباسورد
drop policy if exists cls_lines_read   on public.cls_lines;
drop policy if exists cls_lines_insert on public.cls_lines;
drop policy if exists cls_lines_update on public.cls_lines;
drop policy if exists cls_cfg_read     on public.cls_cfg;
drop policy if exists cls_cfg_insert   on public.cls_cfg;
drop policy if exists cls_cfg_update   on public.cls_cfg;
create policy cls_lines_read on public.cls_lines for select to anon using (true);
create policy cls_cfg_read   on public.cls_cfg   for select to anon using (true);

grant usage on schema public to anon;
revoke insert, update, delete on public.cls_lines from anon;
revoke insert, update, delete on public.cls_cfg   from anon;
grant select on public.cls_lines to anon;
grant select on public.cls_cfg   to anon;

create or replace function public.check_cls_pw(p_pw text)
returns boolean language sql security definer set search_path = public as $$
  select p_pw is not distinct from '2000';
$$;

create or replace function public.save_cls(p_pw text, p_lines jsonb, p_cfg jsonb default null)
returns int language plpgsql security definer set search_path = public as $$
declare n int := 0;
begin
  if p_pw is distinct from '2000' then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  insert into public.cls_lines (k, cc, type, an, sub, t)
  select x.k, x.cc, x.type, x.an, x.sub, coalesce(x.t, 0)
  from jsonb_to_recordset(coalesce(p_lines, '[]'::jsonb)) as x(k text, cc text, type text, an text, sub text, t bigint)
  on conflict (k) do update
    set cc = excluded.cc, type = excluded.type, an = excluded.an, sub = excluded.sub, t = excluded.t;
  get diagnostics n = row_count;
  if p_cfg is not null then
    insert into public.cls_cfg (id, cfg, updated)
    values (1, p_cfg, (extract(epoch from now()) * 1000)::bigint)
    on conflict (id) do update set cfg = excluded.cfg, updated = excluded.updated;
  end if;
  return n;
end $$;

revoke all on function public.check_cls_pw(text) from public;
revoke all on function public.save_cls(text, jsonb, jsonb) from public;
grant execute on function public.check_cls_pw(text) to anon;
grant execute on function public.save_cls(text, jsonb, jsonb) to anon;
