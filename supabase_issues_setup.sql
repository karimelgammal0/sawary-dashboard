-- جدول ملاحظات المستخلصات للمراجعة (بيتعبّى من cert_meta.issues الموجودة فعلاً في القاعدة)
-- شغّله مرة واحدة في Supabase SQL Editor. التشغيل تاني مش بيمسح حالتك لو الجدول فيه بيانات.
create table if not exists public.cert_issues (
  id        bigserial primary key,
  sev       text,            -- high / med / low
  type      text,            -- نوع الملاحظة (t)
  ent       text,            -- كود المورد/المقاول
  party     text,
  cat       text,
  cert      int,             -- رقم المستخلص
  msg       text,
  file      text,
  val_a     double precision,
  val_b     double precision,
  diff      double precision,
  status    text not null default 'مفتوح',   -- غيّره لـ «تم الإصلاح» بعد المراجعة
  fix_note  text,
  created_at timestamptz not null default now()
);

-- مقفول على anon (القراءة والتعديل من Supabase Table Editor بس)
alter table public.cert_issues enable row level security;

insert into public.cert_issues (sev, type, ent, party, cat, cert, msg, file, val_a, val_b, diff)
select x->>'sev', x->>'t', x->>'ent', x->>'party', x->>'cat',
       nullif(x->>'cert','')::int, x->>'msg', x->>'file',
       nullif(x->>'a','')::double precision, nullif(x->>'b','')::double precision, nullif(x->>'diff','')::double precision
from public.cert_meta m, jsonb_array_elements(m.issues) x
where m.id = 1
  and not exists (select 1 from public.cert_issues);

select count(*) as issues_saved from public.cert_issues;
