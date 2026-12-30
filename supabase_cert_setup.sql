-- Sawary dashboard: بيانات المستخلصات كجداول (شغّله مرة واحدة في Supabase > SQL Editor؛ آمن لو اتشغل تاني)
-- بعد ما تشغّله: افتح الداشبورد > الإعدادات > «⬆️ رفع البيانات للسيرفر (أول مرة)» (بعد وضع التعديل بالباسورد).

-- جدول الجهات (كل كود = صف واحد، آخر مستخلص تراكمي)
create table if not exists public.cert_entities (
  ent        text primary key,            -- كود الجهة
  party      text,                        -- المقاول / المورد
  cat        text,                        -- المجلد (نوع التوريد الأصلي)
  sub        text,
  work       text,
  file       text,
  ncerts     int,
  lastcert   int,                         -- رقم آخر مستخلص
  date       date,                        -- تاريخ آخر مستخلص (تاريخ حقيقي)
  contract   text,
  works      numeric(18,2) default 0,     -- إجمالي الأعمال
  vat        numeric(18,2) default 0,
  retention  numeric(18,2) default 0,
  tax_ded    numeric(18,2) default 0,
  site_ded   numeric(18,2) default 0,
  adv_ded    numeric(18,2) default 0,
  cash_ded   numeric(18,2) default 0,
  misc_ded   numeric(18,2) default 0,
  other_ded  numeric(18,2) default 0,
  prev_paid  numeric(18,2) default 0,
  due        numeric(18,2) default 0,
  nrows      int,
  rowsum     numeric(18,2),
  certs      jsonb not null default '[]'::jsonb,  -- ملخص كل مستخلص
  partial    boolean not null default false,       -- true = اتبنى من اللوج وبياناته ناقصة
  t          bigint not null default 0
);

-- جدول البنود (سطر لكل بند في آخر مستخلص)
create table if not exists public.cert_rows (
  ent  text not null references public.cert_entities(ent) on delete cascade,
  seq  int  not null,
  g    text,                              -- المجموعة
  d    text,                              -- البند
  q    double precision,                  -- الكمية
  a    numeric(18,2),                     -- الإجمالي
  u    text,                              -- الوحدة
  p    double precision,                  -- السعر
  b    text,                              -- بند الدراسة
  primary key (ent, seq)
);
-- العمارة والدور والشقة اللي اتقرت من نص البند أو عنوان مجموعته
alter table public.cert_rows add column if not exists bl text, add column if not exists fl text, add column if not exists sh text;

-- المجاميع والملاحظات (صف واحد)
create table if not exists public.cert_meta (
  id      int primary key,
  cats    jsonb not null default '[]'::jsonb,
  boq     jsonb not null default '[]'::jsonb,
  timeline jsonb not null default '[]'::jsonb,
  issues  jsonb not null default '[]'::jsonb,
  meta    jsonb not null default '{}'::jsonb,
  updated bigint not null default 0
);

alter table public.cert_entities enable row level security;
alter table public.cert_rows     enable row level security;
alter table public.cert_meta     enable row level security;

drop policy if exists cert_entities_read on public.cert_entities;
drop policy if exists cert_rows_read     on public.cert_rows;
drop policy if exists cert_meta_read     on public.cert_meta;
create policy cert_entities_read on public.cert_entities for select to anon using (true);
create policy cert_rows_read     on public.cert_rows     for select to anon using (true);
create policy cert_meta_read     on public.cert_meta     for select to anon using (true);

grant usage on schema public to anon;
revoke insert, update, delete on public.cert_entities from anon;
revoke insert, update, delete on public.cert_rows     from anon;
revoke insert, update, delete on public.cert_meta     from anon;
grant select on public.cert_entities to anon;
grant select on public.cert_rows     to anon;
grant select on public.cert_meta     to anon;

-- الكتابة بس من خلال الدوال دي (بتتحقق من نفس باسورد التعديل)
-- بتستبدل بنود كل كود موجود في p_replace وتعمل upsert للجهات
create or replace function public.save_cert(p_pw text, p_ents jsonb, p_rows jsonb, p_replace text[] default null)
returns int language plpgsql security definer set search_path = public as $$
declare n int := 0; reps text[];
begin
  if p_pw is distinct from '2000' then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  reps := coalesce(p_replace, (select array_agg(e->>'ent') from jsonb_array_elements(coalesce(p_ents,'[]'::jsonb)) e));
  delete from public.cert_rows where ent = any(coalesce(reps, array[]::text[]));
  insert into public.cert_entities
  select * from jsonb_populate_recordset(null::public.cert_entities, coalesce(p_ents,'[]'::jsonb))
  on conflict (ent) do update set
    party=excluded.party, cat=excluded.cat, sub=excluded.sub, work=excluded.work, file=excluded.file,
    ncerts=excluded.ncerts, lastcert=excluded.lastcert, date=excluded.date, contract=excluded.contract,
    works=excluded.works, vat=excluded.vat, retention=excluded.retention, tax_ded=excluded.tax_ded,
    site_ded=excluded.site_ded, adv_ded=excluded.adv_ded, cash_ded=excluded.cash_ded, misc_ded=excluded.misc_ded,
    other_ded=excluded.other_ded, prev_paid=excluded.prev_paid, due=excluded.due, nrows=excluded.nrows,
    rowsum=excluded.rowsum, certs=excluded.certs, partial=excluded.partial, t=excluded.t;
  get diagnostics n = row_count;
  insert into public.cert_rows (ent, seq, g, d, q, a, u, p, b, bl, fl, sh)
  select x.ent, x.seq, x.g, x.d, x.q, x.a, x.u, x.p, x.b, x.bl, x.fl, x.sh
  from jsonb_to_recordset(coalesce(p_rows,'[]'::jsonb)) as x(ent text, seq int, g text, d text, q double precision, a numeric, u text, p double precision, b text, bl text, fl text, sh text);
  return n;
end $$;

create or replace function public.save_cert_meta(p_pw text, p_meta jsonb)
returns void language plpgsql security definer set search_path = public as $$
begin
  if p_pw is distinct from '2000' then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  insert into public.cert_meta (id, cats, boq, timeline, issues, meta, updated)
  values (1, coalesce(p_meta->'cats','[]'::jsonb), coalesce(p_meta->'boq','[]'::jsonb), coalesce(p_meta->'timeline','[]'::jsonb),
          coalesce(p_meta->'issues','[]'::jsonb), coalesce(p_meta->'meta','{}'::jsonb), (extract(epoch from now()) * 1000)::bigint)
  on conflict (id) do update set cats=excluded.cats, boq=excluded.boq, timeline=excluded.timeline,
    issues=excluded.issues, meta=excluded.meta, updated=excluded.updated;
end $$;

revoke all on function public.save_cert(text, jsonb, jsonb, text[]) from public;
revoke all on function public.save_cert_meta(text, jsonb)           from public;
grant execute on function public.save_cert(text, jsonb, jsonb, text[]) to anon;
grant execute on function public.save_cert_meta(text, jsonb)           to anon;
