-- Sawary dashboard: classification storage (run once in Supabase > SQL Editor)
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

drop policy if exists cls_lines_read   on public.cls_lines;
drop policy if exists cls_lines_insert on public.cls_lines;
drop policy if exists cls_lines_update on public.cls_lines;
drop policy if exists cls_cfg_read     on public.cls_cfg;
drop policy if exists cls_cfg_insert   on public.cls_cfg;
drop policy if exists cls_cfg_update   on public.cls_cfg;

create policy cls_lines_read   on public.cls_lines for select to anon using (true);
create policy cls_lines_insert on public.cls_lines for insert to anon with check (true);
create policy cls_lines_update on public.cls_lines for update to anon using (true) with check (true);
create policy cls_cfg_read     on public.cls_cfg   for select to anon using (true);
create policy cls_cfg_insert   on public.cls_cfg   for insert to anon with check (true);
create policy cls_cfg_update   on public.cls_cfg   for update to anon using (true) with check (true);

grant usage on schema public to anon;
grant select, insert, update on public.cls_lines to anon;
grant select, insert, update on public.cls_cfg   to anon;
