-- ============================================================
-- ACADEMIX Online — حجوزات التدريب الميداني
-- نفّذ الملف ده في Supabase Dashboard → SQL Editor → New query → Run
-- (بعد ما تنفّذه، صفحة التدريب ولوحة الأدمن هيشتغلوا)
--
-- ملحوظة مهمة: ملف schema.sql الأصلي نسي الـ GRANTs وكسر الموقع
-- بخطأ 42501 — الملف ده فيه الـ GRANTs كاملة، متنفّذوش من غيرها.
-- ============================================================

-- ---------- training_bookings: حجوزات يوم التدريب الميداني ----------
create table if not exists public.training_bookings (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.profiles(id) on delete cascade,
  name text not null,
  phone text not null,
  preferred_date date,
  notes text default '',
  status text not null default 'pending' check (status in ('pending', 'confirmed', 'cancelled')),
  created_at timestamptz not null default now()
);

-- ============================================================
-- RLS: الطالب يبعت ويقرأ حجوزاته بس؛ الأدمن يدير الكل
-- ============================================================
alter table public.training_bookings enable row level security;

drop policy if exists "training: student insert own" on public.training_bookings;
create policy "training: student insert own" on public.training_bookings
  for insert with check (student_id = auth.uid());

drop policy if exists "training: student read own" on public.training_bookings;
create policy "training: student read own" on public.training_bookings
  for select using (student_id = auth.uid() or public.is_admin());

drop policy if exists "training: admin update" on public.training_bookings;
create policy "training: admin update" on public.training_bookings
  for update using (public.is_admin()) with check (public.is_admin());

-- ============================================================
-- GRANTs — لازمين عشان الـ anon/authenticated يقدروا يوصلوا
-- للجدول أصلاً (من غيرهم RLS لوحده مش كفاية — خطأ 42501)
-- ============================================================
grant select, insert, update, delete on public.training_bookings to anon, authenticated;
grant usage, select on all sequences in schema public to anon, authenticated;
alter default privileges in schema public grant select, insert, update, delete on tables to anon, authenticated;
alter default privileges in schema public grant usage, select on sequences to anon, authenticated;
