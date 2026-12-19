-- ============================================================
-- ACADEMIX — حسابات المحاضرين + بيع الشيتات بطلب دفع
-- نفّذ الملف ده كاملاً في Supabase Dashboard → SQL Editor
-- ============================================================
create extension if not exists pgcrypto with schema extensions;

-- ---------- sheets: الشيتات وأسعارها (الأدمن بيحدد السعر) ----------
create table if not exists public.sheets (
  key text primary key,
  title text not null,
  price_egp numeric(10,2) not null default 0,
  is_active boolean not null default true,
  sort_order int not null default 0
);
insert into public.sheets (key, title, sort_order) values
  ('level', 'شيت الميزانية', 1),
  ('traverse', 'شيت الترافيرس', 2),
  ('cutfill', 'شيت حصر الحفر والردم', 3)
on conflict (key) do nothing;

-- طلب الدفع ممكن يبقى لشيت بدل كورس
alter table public.payment_requests
  add column if not exists sheet_key text references public.sheets(key) on delete set null;

-- ---------- lecturers: حسابات المحاضرين ----------
create table if not exists public.lecturers (
  id uuid primary key default gen_random_uuid(),
  full_name text not null,
  username text not null unique,
  password_hash text not null default '',
  commission_percent numeric(5,2) not null default 0
    check (commission_percent >= 0 and commission_percent <= 100),
  is_active boolean not null default true,
  failed_attempts int not null default 0,
  locked_until timestamptz,
  created_at timestamptz not null default now()
);

-- الحاجات اللي تخص كل محاضر (كورسات وشيتات)
create table if not exists public.lecturer_items (
  id uuid primary key default gen_random_uuid(),
  lecturer_id uuid not null references public.lecturers(id) on delete cascade,
  item_type text not null check (item_type in ('course','sheet')),
  course_id uuid references public.courses(id) on delete cascade,
  sheet_key text references public.sheets(key) on delete cascade,
  check ((item_type = 'course' and course_id is not null and sheet_key is null)
      or (item_type = 'sheet' and sheet_key is not null and course_id is null))
);
create unique index if not exists lecturer_items_course_uq
  on public.lecturer_items (lecturer_id, course_id) where item_type = 'course';
create unique index if not exists lecturer_items_sheet_uq
  on public.lecturer_items (lecturer_id, sheet_key) where item_type = 'sheet';

-- جلسات دخول المحاضرين (توكن عشوائي، 30 يوم)
create table if not exists public.lecturer_sessions (
  token uuid primary key default gen_random_uuid(),
  lecturer_id uuid not null references public.lecturers(id) on delete cascade,
  expires_at timestamptz not null default now() + interval '30 days',
  created_at timestamptz not null default now()
);

-- ---------- RLS ----------
alter table public.sheets enable row level security;
alter table public.lecturers enable row level security;
alter table public.lecturer_items enable row level security;
alter table public.lecturer_sessions enable row level security;

drop policy if exists "sheets: public read" on public.sheets;
create policy "sheets: public read" on public.sheets for select using (true);
drop policy if exists "sheets: admin write" on public.sheets;
create policy "sheets: admin write" on public.sheets
  for all using (public.is_admin()) with check (public.is_admin());

drop policy if exists "lecturers: admin all" on public.lecturers;
create policy "lecturers: admin all" on public.lecturers
  for all using (public.is_admin()) with check (public.is_admin());
drop policy if exists "lecturer_items: admin all" on public.lecturer_items;
create policy "lecturer_items: admin all" on public.lecturer_items
  for all using (public.is_admin()) with check (public.is_admin());
-- lecturer_sessions: مفيش سياسات — الوصول من الدوال بس

grant select on public.sheets to anon, authenticated;
grant select, insert, update, delete on public.sheets, public.lecturers, public.lecturer_items to authenticated;

-- إلغاء الشامل: سعر صفر = مش متاح للشراء (الاشتراكات القديمة تفضل شغالة)
insert into public.settings (key, value) values ('bundle_price_egp', '0'::jsonb)
on conflict (key) do update set value = '0'::jsonb;

-- ---------- دوال المحاضرين ----------
-- الأدمن يضبط باسورد المحاضر (بيتخزن مشفّر bcrypt، مش نص صريح)
create or replace function public.admin_set_lecturer_password(p_lecturer_id uuid, p_password text)
returns void language plpgsql security definer set search_path = public, extensions as $$
begin
  if not public.is_admin() then raise exception 'not admin'; end if;
  if length(coalesce(p_password,'')) < 6 then raise exception 'password too short'; end if;
  update public.lecturers
     set password_hash = crypt(p_password, gen_salt('bf')),
         failed_attempts = 0, locked_until = null
   where id = p_lecturer_id;
end $$;

-- دخول المحاضر باسم مستخدم وباسورد
create or replace function public.lecturer_login(p_username text, p_password text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare
  v public.lecturers%rowtype;
  v_token uuid;
begin
  select * into v from public.lecturers
   where lower(username) = lower(trim(coalesce(p_username,'')));
  if not found or not v.is_active then
    return jsonb_build_object('ok', false, 'error', 'بيانات الدخول غلط أو الحساب موقوف');
  end if;
  if v.locked_until is not null and v.locked_until > now() then
    return jsonb_build_object('ok', false, 'error', 'الحساب مقفول مؤقتاً بسبب محاولات غلط كتير — جرّب بعد شوية');
  end if;
  if v.password_hash = '' or v.password_hash <> crypt(coalesce(p_password,''), v.password_hash) then
    update public.lecturers
       set failed_attempts = failed_attempts + 1,
           locked_until = case when failed_attempts + 1 >= 5 then now() + interval '15 minutes' else locked_until end
     where id = v.id;
    return jsonb_build_object('ok', false, 'error', 'بيانات الدخول غلط');
  end if;
  update public.lecturers set failed_attempts = 0, locked_until = null where id = v.id;
  delete from public.lecturer_sessions where lecturer_id = v.id and expires_at < now();
  insert into public.lecturer_sessions (lecturer_id) values (v.id) returning token into v_token;
  return jsonb_build_object('ok', true, 'token', v_token,
    'full_name', v.full_name, 'commission_percent', v.commission_percent);
end $$;

create or replace function public.lecturer_logout(p_token uuid)
returns void language sql security definer set search_path = public as $$
  delete from public.lecturer_sessions where token = p_token;
$$;

-- لوحة بيانات المحاضر: حاجته بس، والمبيعات من طلبات الدفع المقبولة
create or replace function public.lecturer_dashboard(p_token uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_id uuid;
  v public.lecturers%rowtype;
  v_courses jsonb; v_sheets jsonb; v_recent jsonb;
  v_total_sales numeric; v_total_count int;
begin
  select lecturer_id into v_id from public.lecturer_sessions
   where token = p_token and expires_at > now();
  if v_id is null then
    return jsonb_build_object('ok', false, 'error', 'الجلسة انتهت — سجّل دخول تاني');
  end if;
  select * into v from public.lecturers where id = v_id;
  if not found or not v.is_active then
    return jsonb_build_object('ok', false, 'error', 'الحساب موقوف — تواصل مع إدارة المنصة');
  end if;

  select coalesce(jsonb_agg(row_to_json(t) order by t.sort_order), '[]'::jsonb) into v_courses
  from (
    select c.id as course_id, c.title, c.sort_order,
      (select count(distinct s.student_id) from public.subscriptions s
        where s.course_id = c.id) as subscribers_total,
      (select count(distinct s.student_id) from public.subscriptions s
        where s.course_id = c.id and s.status = 'active'
          and (s.expires_at is null or s.expires_at > now())) as subscribers_active,
      (select count(*) from public.payment_requests pr
        where pr.course_id = c.id and pr.status = 'approved' and not pr.is_bundle) as sales_count,
      (select coalesce(sum(pr.amount_egp),0) from public.payment_requests pr
        where pr.course_id = c.id and pr.status = 'approved' and not pr.is_bundle) as sales_total,
      (select coalesce(jsonb_agg(row_to_json(l) order by l.sort_order), '[]'::jsonb) from (
         select le.title, le.sort_order, le.is_free,
           (select count(distinct p.student_id) from public.progress p
             where p.lesson_id = le.id and p.is_done) as done_count
         from public.lessons le where le.course_id = c.id
       ) l) as lessons
    from public.lecturer_items li
    join public.courses c on c.id = li.course_id
    where li.lecturer_id = v_id and li.item_type = 'course'
  ) t;

  select coalesce(jsonb_agg(row_to_json(t) order by t.sort_order), '[]'::jsonb) into v_sheets
  from (
    select sh.key as sheet_key, sh.title, sh.sort_order, sh.price_egp,
      (select count(distinct pr.student_id) from public.payment_requests pr
        where pr.sheet_key = sh.key and pr.status = 'approved') as buyers,
      (select count(*) from public.payment_requests pr
        where pr.sheet_key = sh.key and pr.status = 'approved') as sales_count,
      (select coalesce(sum(pr.amount_egp),0) from public.payment_requests pr
        where pr.sheet_key = sh.key and pr.status = 'approved') as sales_total
    from public.lecturer_items li
    join public.sheets sh on sh.key = li.sheet_key
    where li.lecturer_id = v_id and li.item_type = 'sheet'
  ) t;

  select coalesce(sum(amount_egp),0), count(*) into v_total_sales, v_total_count
  from public.payment_requests pr
  where pr.status = 'approved' and not pr.is_bundle
    and (pr.course_id in (select course_id from public.lecturer_items
                           where lecturer_id = v_id and item_type = 'course')
      or pr.sheet_key in (select sheet_key from public.lecturer_items
                           where lecturer_id = v_id and item_type = 'sheet'));

  select coalesce(jsonb_agg(row_to_json(t) order by t.created_at desc), '[]'::jsonb) into v_recent
  from (
    select pr.created_at, pr.amount_egp,
      coalesce(c.title, sh.title, '—') as item_title,
      coalesce(p.full_name, p.email, 'طالب') as student_name
    from public.payment_requests pr
    left join public.courses c on c.id = pr.course_id
    left join public.sheets sh on sh.key = pr.sheet_key
    left join public.profiles p on p.id = pr.student_id
    where pr.status = 'approved' and not pr.is_bundle
      and (pr.course_id in (select course_id from public.lecturer_items
                             where lecturer_id = v_id and item_type = 'course')
        or pr.sheet_key in (select sheet_key from public.lecturer_items
                             where lecturer_id = v_id and item_type = 'sheet'))
    order by pr.created_at desc limit 50
  ) t;

  return jsonb_build_object(
    'ok', true,
    'full_name', v.full_name,
    'username', v.username,
    'commission_percent', v.commission_percent,
    'total_sales', v_total_sales,
    'total_sales_count', v_total_count,
    'commission_amount', round(v_total_sales * v.commission_percent / 100, 2),
    'courses', v_courses,
    'sheets', v_sheets,
    'recent_sales', v_recent
  );
end $$;

revoke all on function public.admin_set_lecturer_password(uuid, text) from public, anon;
grant execute on function public.admin_set_lecturer_password(uuid, text) to authenticated;
grant execute on function public.lecturer_login(text, text) to anon, authenticated;
grant execute on function public.lecturer_logout(uuid) to anon, authenticated;
grant execute on function public.lecturer_dashboard(uuid) to anon, authenticated;

-- ===== تحديث 2026-12-19: المبيعات من تاريخ إنشاء حساب المحاضر بس =====
-- ACADEMIX — مبيعات المحاضر تتحسب من تاريخ إنشاء حسابه بس
-- المبيعات اللي قبل إنشاء الحساب ما تدخلش في إجمالي مبيعاته ولا المستحق له.
-- عدد المشتركين الحاليين واللي خلّصوا الدروس يفضل باين زي ما هو (متابعة، مش فلوس).
alter table public.lecturers
  add column if not exists counts_from timestamptz not null default now();

create or replace function public.lecturer_dashboard(p_token uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_id uuid;
  v public.lecturers%rowtype;
  v_courses jsonb; v_sheets jsonb; v_recent jsonb;
  v_total_sales numeric; v_total_count int;
begin
  select lecturer_id into v_id from public.lecturer_sessions
   where token = p_token and expires_at > now();
  if v_id is null then
    return jsonb_build_object('ok', false, 'error', 'الجلسة انتهت — سجّل دخول تاني');
  end if;
  select * into v from public.lecturers where id = v_id;
  if not found or not v.is_active then
    return jsonb_build_object('ok', false, 'error', 'الحساب موقوف — تواصل مع إدارة المنصة');
  end if;

  select coalesce(jsonb_agg(row_to_json(t) order by t.sort_order), '[]'::jsonb) into v_courses
  from (
    select c.id as course_id, c.title, c.sort_order,
      (select count(distinct s.student_id) from public.subscriptions s
        where s.course_id = c.id) as subscribers_total,
      (select count(distinct s.student_id) from public.subscriptions s
        where s.course_id = c.id and s.status = 'active'
          and (s.expires_at is null or s.expires_at > now())) as subscribers_active,
      (select count(*) from public.payment_requests pr
        where pr.course_id = c.id and pr.status = 'approved' and not pr.is_bundle and coalesce(pr.reviewed_at, pr.created_at) >= v.counts_from) as sales_count,
      (select coalesce(sum(pr.amount_egp),0) from public.payment_requests pr
        where pr.course_id = c.id and pr.status = 'approved' and not pr.is_bundle and coalesce(pr.reviewed_at, pr.created_at) >= v.counts_from) as sales_total,
      (select coalesce(jsonb_agg(row_to_json(l) order by l.sort_order), '[]'::jsonb) from (
         select le.title, le.sort_order, le.is_free,
           (select count(distinct p.student_id) from public.progress p
             where p.lesson_id = le.id and p.is_done) as done_count
         from public.lessons le where le.course_id = c.id
       ) l) as lessons
    from public.lecturer_items li
    join public.courses c on c.id = li.course_id
    where li.lecturer_id = v_id and li.item_type = 'course'
  ) t;

  select coalesce(jsonb_agg(row_to_json(t) order by t.sort_order), '[]'::jsonb) into v_sheets
  from (
    select sh.key as sheet_key, sh.title, sh.sort_order, sh.price_egp,
      (select count(distinct pr.student_id) from public.payment_requests pr
        where pr.sheet_key = sh.key and pr.status = 'approved' and coalesce(pr.reviewed_at, pr.created_at) >= v.counts_from) as buyers,
      (select count(*) from public.payment_requests pr
        where pr.sheet_key = sh.key and pr.status = 'approved' and coalesce(pr.reviewed_at, pr.created_at) >= v.counts_from) as sales_count,
      (select coalesce(sum(pr.amount_egp),0) from public.payment_requests pr
        where pr.sheet_key = sh.key and pr.status = 'approved' and coalesce(pr.reviewed_at, pr.created_at) >= v.counts_from) as sales_total
    from public.lecturer_items li
    join public.sheets sh on sh.key = li.sheet_key
    where li.lecturer_id = v_id and li.item_type = 'sheet'
  ) t;

  select coalesce(sum(amount_egp),0), count(*) into v_total_sales, v_total_count
  from public.payment_requests pr
  where pr.status = 'approved' and not pr.is_bundle and coalesce(pr.reviewed_at, pr.created_at) >= v.counts_from
    and (pr.course_id in (select course_id from public.lecturer_items
                           where lecturer_id = v_id and item_type = 'course')
      or pr.sheet_key in (select sheet_key from public.lecturer_items
                           where lecturer_id = v_id and item_type = 'sheet'));

  select coalesce(jsonb_agg(row_to_json(t) order by t.created_at desc), '[]'::jsonb) into v_recent
  from (
    select pr.created_at, pr.amount_egp,
      coalesce(c.title, sh.title, '—') as item_title,
      coalesce(p.full_name, p.email, 'طالب') as student_name
    from public.payment_requests pr
    left join public.courses c on c.id = pr.course_id
    left join public.sheets sh on sh.key = pr.sheet_key
    left join public.profiles p on p.id = pr.student_id
    where pr.status = 'approved' and not pr.is_bundle and coalesce(pr.reviewed_at, pr.created_at) >= v.counts_from
      and (pr.course_id in (select course_id from public.lecturer_items
                             where lecturer_id = v_id and item_type = 'course')
        or pr.sheet_key in (select sheet_key from public.lecturer_items
                             where lecturer_id = v_id and item_type = 'sheet'))
    order by pr.created_at desc limit 50
  ) t;

  return jsonb_build_object(
    'ok', true,
    'full_name', v.full_name,
    'username', v.username,
    'commission_percent', v.commission_percent,
    'counts_from', v.counts_from,
    'total_sales', v_total_sales,
    'total_sales_count', v_total_count,
    'commission_amount', round(v_total_sales * v.commission_percent / 100, 2),
    'courses', v_courses,
    'sheets', v_sheets,
    'recent_sales', v_recent
  );
end $$;
