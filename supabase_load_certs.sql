-- تحميل المستخلصات من ملف cert_data.json على GitHub إلى جداول Supabase
-- شغّل الملف ده مرة واحدة (بيجهّز الدالة). بعدها كل دفعة جديدة = سطر واحد: select public.load_certs_from_github();

create extension if not exists http with schema extensions;

-- الدالة الأساسية: بتاخد JSON (نفس شكل cert_data.json) وتكتبه في الجداول
drop function if exists public.apply_cert_json(jsonb, text[]);
create or replace function public.apply_cert_json(js jsonb, p_only text[] default null)
returns text language plpgsql as $$
declare n_ent int; n_rows int; n_iss int; n_del int := 0;
begin
  insert into public.cert_entities (ent,party,cat,sub,work,file,ncerts,lastcert,date,contract,works,vat,retention,tax_ded,site_ded,adv_ded,cash_ded,misc_ded,other_ded,prev_paid,due,nrows,rowsum,certs,partial,t)
  select e->>'ent', e->>'party', e->>'cat', e->>'sub', e->>'work', e->>'file',
         nullif(e->>'ncerts','')::int, nullif(e->>'lastcert','')::int, nullif(e->>'date','')::date, e->>'contract',
         coalesce(nullif(e->>'works','')::numeric,0), coalesce(nullif(e->>'vat','')::numeric,0), coalesce(nullif(e->>'retention','')::numeric,0),
         coalesce(nullif(e->>'tax_ded','')::numeric,0), coalesce(nullif(e->>'site_ded','')::numeric,0), coalesce(nullif(e->>'adv_ded','')::numeric,0),
         coalesce(nullif(e->>'cash_ded','')::numeric,0), coalesce(nullif(e->>'misc_ded','')::numeric,0), coalesce(nullif(e->>'other_ded','')::numeric,0),
         coalesce(nullif(e->>'prev_paid','')::numeric,0), coalesce(nullif(e->>'due','')::numeric,0),
         nullif(e->>'nrows','')::int, nullif(e->>'rowsum','')::numeric,
         coalesce(e->'certs','[]'::jsonb), coalesce((e->>'partial')::boolean,false), (extract(epoch from clock_timestamp())*1000)::bigint
  from jsonb_array_elements(js->'entities') e
  where p_only is null or (e->>'ent') = any(p_only)
  on conflict (ent) do update set
    party=excluded.party, cat=excluded.cat, sub=excluded.sub, work=excluded.work, file=excluded.file,
    ncerts=excluded.ncerts, lastcert=excluded.lastcert, date=excluded.date, contract=excluded.contract,
    works=excluded.works, vat=excluded.vat, retention=excluded.retention, tax_ded=excluded.tax_ded,
    site_ded=excluded.site_ded, adv_ded=excluded.adv_ded, cash_ded=excluded.cash_ded, misc_ded=excluded.misc_ded,
    other_ded=excluded.other_ded, prev_paid=excluded.prev_paid, due=excluded.due, nrows=excluded.nrows,
    rowsum=excluded.rowsum, certs=excluded.certs, partial=excluded.partial, t=excluded.t;
  get diagnostics n_ent = row_count;

  -- تحميل كامل: أي جهة مش موجودة في الملف (اتمسحت أو اتنقلت أو اتغير اسمها) تتشال هي وبنودها وملاحظاتها المفتوحة
  if p_only is null then
    with keep as (select e->>'ent' ent from jsonb_array_elements(js->'entities') e)
    delete from public.cert_rows where ent not in (select ent from keep);
    if to_regclass('public.cert_issues') is not null then
      delete from public.cert_issues where status = 'مفتوح' and fix_note is null
        and ent not in (select e->>'ent' from jsonb_array_elements(js->'entities') e);
    end if;
    delete from public.cert_entities where ent not in (select e->>'ent' from jsonb_array_elements(js->'entities') e);
    get diagnostics n_del = row_count;
  end if;

  delete from public.cert_rows
  where ent in (select e->>'ent' from jsonb_array_elements(js->'entities') e where p_only is null or (e->>'ent') = any(p_only));
  insert into public.cert_rows (ent, seq, g, d, q, a, u, p, b, bl, fl, sh)
  select e->>'ent', t.ord::int, r->>'g', r->>'d', nullif(r->>'q','')::double precision, nullif(r->>'a','')::numeric,
         r->>'u', nullif(r->>'p','')::double precision, nullif(r->>'b',''), nullif(r->>'bl',''), nullif(r->>'fl',''), nullif(r->>'sh','')
  from jsonb_array_elements(js->'entities') e,
       lateral jsonb_array_elements(coalesce(e->'rows','[]'::jsonb)) with ordinality as t(r, ord)
  where p_only is null or (e->>'ent') = any(p_only);
  get diagnostics n_rows = row_count;

  insert into public.cert_meta (id, cats, boq, timeline, issues, meta, updated)
  values (1, coalesce(js->'cats','[]'::jsonb), coalesce(js->'boq','[]'::jsonb), coalesce(js->'timeline','[]'::jsonb),
          coalesce(js->'issues','[]'::jsonb), coalesce(js->'meta','{}'::jsonb), (extract(epoch from clock_timestamp())*1000)::bigint)
  on conflict (id) do update set cats=excluded.cats, boq=excluded.boq, timeline=excluded.timeline,
    issues=excluded.issues, meta=excluded.meta, updated=excluded.updated;

  -- جدول ملاحظات المراجعة: بيمسح المفتوح اللي مفيهوش ملاحظة إصلاح للجهات المحدّثة ويضيف الجديد
  if to_regclass('public.cert_issues') is not null then
    delete from public.cert_issues
    where status = 'مفتوح' and fix_note is null and (p_only is null or ent = any(p_only));
    insert into public.cert_issues (sev, type, ent, party, cat, cert, msg, file, val_a, val_b, diff)
    select x->>'sev', x->>'t', x->>'ent', x->>'party', x->>'cat', nullif(x->>'cert','')::int, x->>'msg', x->>'file',
           nullif(x->>'a','')::double precision, nullif(x->>'b','')::double precision, nullif(x->>'diff','')::double precision
    from jsonb_array_elements(js->'issues') x
    where (p_only is null or (x->>'ent') = any(p_only))
      and not exists (select 1 from public.cert_issues i
                      where i.ent = x->>'ent' and i.msg = x->>'msg' and coalesce(i.cert,-1) = coalesce(nullif(x->>'cert','')::int,-1));
    get diagnostics n_iss = row_count;
  end if;
  return format('جهات: %s • بنود: %s • ملاحظات جديدة: %s • جهات اتشالت: %s', n_ent, n_rows, coalesce(n_iss,0), n_del);
end $$;

-- بتجيب الملف من GitHub Pages وتطبّقه
create or replace function public.load_certs_from_github(
  p_only text[] default null,
  p_url  text   default 'https://karimelgammal0.github.io/sawary-dashboard/cert_data.json')
returns text language plpgsql as $$
declare js jsonb; body text;
begin
  perform extensions.http_set_curlopt('CURLOPT_TIMEOUT','120');
  select content into body from extensions.http_get(p_url || '?t=' || floor(extract(epoch from clock_timestamp()))::text);
  if body is null or left(body,1) <> '{' then raise exception 'الملف مش JSON — تأكد إن GitHub Pages شغال'; end if;
  js := body::jsonb;
  return public.apply_cert_json(js, p_only);
end $$;

revoke all on function public.apply_cert_json(jsonb, text[]) from public, anon, authenticated;
revoke all on function public.load_certs_from_github(text[], text) from public, anon, authenticated;

-- شغّل الدفعتين كاملين دلوقتي:
select public.load_certs_from_github();
select (select count(*) from public.cert_entities) as ents_now, (select count(*) from public.cert_rows) as rows_now;
