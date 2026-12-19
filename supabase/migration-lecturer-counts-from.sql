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
