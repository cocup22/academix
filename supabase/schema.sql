-- ============================================================
-- ACADEMIX Online — Supabase Schema (نفّذ الملف ده كاملاً في
-- Supabase Dashboard → SQL Editor → New query → Run)
-- ============================================================

-- ---------- profiles: بيانات كل مستخدم ----------
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  email text not null,
  full_name text,
  phone text,
  role text not null default 'student' check (role in ('student', 'admin')),
  created_at timestamptz not null default now()
);

-- إنشاء بروفايل تلقائياً عند تسجيل أي مستخدم جديد
create or replace function public.handle_new_user()
returns trigger as $$
begin
  insert into public.profiles (id, email, full_name, phone)
  values (
    new.id,
    new.email,
    coalesce(new.raw_user_meta_data->>'full_name', ''),
    coalesce(new.raw_user_meta_data->>'phone', '')
  )
  on conflict (id) do nothing;
  return new;
end;
$$ language plpgsql security definer;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute procedure public.handle_new_user();

-- هل المستخدم الحالي أدمن؟ (تستخدم في سياسات RLS)
create or replace function public.is_admin()
returns boolean as $$
  select exists (
    select 1 from public.profiles
    where id = auth.uid() and role = 'admin'
  );
$$ language sql stable security definer;

-- ---------- courses: الكورسات ----------
create table if not exists public.courses (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  description text default '',
  cover_url text,
  sort_order int not null default 0,
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

-- ---------- lessons: دروس كل كورس ----------
create table if not exists public.lessons (
  id uuid primary key default gen_random_uuid(),
  course_id uuid not null references public.courses(id) on delete cascade,
  title text not null,
  description text default '',
  video_url text default '',
  video_path text, -- مسار الفيديو المرفوع في bucket course-videos (خاص، بروابط موقّعة)
  pdf_url text,
  is_free boolean not null default false,
  sort_order int not null default 0,
  duration_minutes int,
  created_at timestamptz not null default now()
);

-- ---------- course_prices: سعر كل كورس لوحده ----------
create table if not exists public.course_prices (
  course_id uuid primary key references public.courses(id) on delete cascade,
  price_egp numeric(10, 2) not null default 0,
  updated_at timestamptz not null default now()
);

-- ---------- settings: إعدادات عامة (الشامل، الدفع، مدة الاشتراك) ----------
create table if not exists public.settings (
  key text primary key,
  value jsonb not null,
  updated_at timestamptz not null default now()
);

-- ---------- subscriptions: الاشتراكات المفعّلة ----------
create table if not exists public.subscriptions (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.profiles(id) on delete cascade,
  course_id uuid references public.courses(id) on delete set null,
  is_bundle boolean not null default false,
  status text not null default 'active' check (status in ('active', 'expired', 'cancelled')),
  starts_at timestamptz not null default now(),
  expires_at timestamptz,
  payment_request_id uuid, -- FK يضاف بعد جدول payment_requests
  created_at timestamptz not null default now()
);

-- ---------- payment_requests: طلبات الدفع اليدوي ----------
create table if not exists public.payment_requests (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.profiles(id) on delete cascade,
  course_id uuid references public.courses(id) on delete set null,
  is_bundle boolean not null default false,
  amount_egp numeric(10, 2) not null,
  method text not null check (method in ('instapay', 'vodafone')),
  sender_number text not null,
  screenshot_path text,
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  admin_note text,
  created_at timestamptz not null default now(),
  reviewed_at timestamptz,
  reviewed_by uuid references public.profiles(id)
);

-- ربط الاشتراك بطلب الدفع (بعد إنشاء الجدولين)
alter table public.subscriptions
  add constraint subscriptions_payment_request_id_fkey
  foreign key (payment_request_id) references public.payment_requests(id);

-- ---------- progress: تقدم الطالب في الدروس ----------
create table if not exists public.progress (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.profiles(id) on delete cascade,
  lesson_id uuid not null references public.lessons(id) on delete cascade,
  is_done boolean not null default true,
  updated_at timestamptz not null default now(),
  unique (student_id, lesson_id)
);

-- ---------- offline_registrations: تسجيل الحضور الأوفلاين ----------
create table if not exists public.offline_registrations (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.profiles(id) on delete cascade,
  course_id uuid not null references public.courses(id) on delete cascade,
  phone text not null,
  notes text default '',
  status text not null default 'pending' check (status in ('pending', 'confirmed', 'cancelled')),
  created_at timestamptz not null default now()
);

-- ============================================================
-- RLS: تفعيل حماية الصفوف + السياسات
-- القاعدة: الطالب يشوف بياناته بس، والأدمن يشوف كل حاجة.
-- ============================================================
alter table public.profiles enable row level security;
alter table public.courses enable row level security;
alter table public.lessons enable row level security;
alter table public.course_prices enable row level security;
alter table public.settings enable row level security;
alter table public.subscriptions enable row level security;
alter table public.payment_requests enable row level security;
alter table public.progress enable row level security;
alter table public.offline_registrations enable row level security;

-- profiles
drop policy if exists "profiles: read own or admin" on public.profiles;
create policy "profiles: read own or admin" on public.profiles
  for select using (id = auth.uid() or public.is_admin());
drop policy if exists "profiles: update own" on public.profiles;
create policy "profiles: update own" on public.profiles
  for update using (id = auth.uid()) with check (id = auth.uid());

-- courses / lessons / prices / settings: قراءة للجميع (حتى بدون دخول — عشان أول درس مجاني)
drop policy if exists "courses: public read" on public.courses;
create policy "courses: public read" on public.courses
  for select using (true);
drop policy if exists "courses: admin write" on public.courses;
create policy "courses: admin write" on public.courses
  for all using (public.is_admin()) with check (public.is_admin());

drop policy if exists "lessons: public read" on public.lessons;
create policy "lessons: public read" on public.lessons
  for select using (true);
drop policy if exists "lessons: admin write" on public.lessons;
create policy "lessons: admin write" on public.lessons
  for all using (public.is_admin()) with check (public.is_admin());

drop policy if exists "course_prices: public read" on public.course_prices;
create policy "course_prices: public read" on public.course_prices
  for select using (true);
drop policy if exists "course_prices: admin write" on public.course_prices;
create policy "course_prices: admin write" on public.course_prices
  for all using (public.is_admin()) with check (public.is_admin());

drop policy if exists "settings: public read" on public.settings;
create policy "settings: public read" on public.settings
  for select using (true);
drop policy if exists "settings: admin write" on public.settings;
create policy "settings: admin write" on public.settings
  for all using (public.is_admin()) with check (public.is_admin());

-- subscriptions: الطالب يقرأ اشتراكاته بس؛ الأدمن يضيف/يعدّل
drop policy if exists "subscriptions: student read own" on public.subscriptions;
create policy "subscriptions: student read own" on public.subscriptions
  for select using (student_id = auth.uid() or public.is_admin());
drop policy if exists "subscriptions: admin write" on public.subscriptions;
create policy "subscriptions: admin write" on public.subscriptions
  for all using (public.is_admin()) with check (public.is_admin());

-- payment_requests: الطالب يبعت ويقرأ طلباته بس؛ الأدمن يراجع الكل
drop policy if exists "payment_requests: student insert own" on public.payment_requests;
create policy "payment_requests: student insert own" on public.payment_requests
  for insert with check (student_id = auth.uid());
drop policy if exists "payment_requests: student read own" on public.payment_requests;
create policy "payment_requests: student read own" on public.payment_requests
  for select using (student_id = auth.uid() or public.is_admin());
drop policy if exists "payment_requests: admin update" on public.payment_requests;
create policy "payment_requests: admin update" on public.payment_requests
  for update using (public.is_admin()) with check (public.is_admin());

-- progress: الطالب يسجّل تقدمه هو بس
drop policy if exists "progress: student own" on public.progress;
create policy "progress: student own" on public.progress
  for all using (student_id = auth.uid() or public.is_admin())
  with check (student_id = auth.uid() or public.is_admin());

-- offline_registrations: الطالب يسجّل ويقرأ تسجيلاته بس؛ الأدمن يدير الكل
drop policy if exists "offline: student insert own" on public.offline_registrations;
create policy "offline: student insert own" on public.offline_registrations
  for insert with check (student_id = auth.uid());
drop policy if exists "offline: student read own" on public.offline_registrations;
create policy "offline: student read own" on public.offline_registrations
  for select using (student_id = auth.uid() or public.is_admin());
drop policy if exists "offline: admin update" on public.offline_registrations;
create policy "offline: admin update" on public.offline_registrations
  for update using (public.is_admin()) with check (public.is_admin());

-- ============================================================
-- Storage buckets + سياساتها
-- pdfs: ملفات الدروس (قراءة عامة) — receipts: صور التحويل (خاصة)
-- ============================================================
insert into storage.buckets (id, name, public)
values ('pdfs', 'pdfs', true), ('receipts', 'receipts', false)
on conflict (id) do nothing;

drop policy if exists "pdfs: public read" on storage.objects;
create policy "pdfs: public read" on storage.objects
  for select using (bucket_id = 'pdfs');
drop policy if exists "pdfs: admin write" on storage.objects;
create policy "pdfs: admin write" on storage.objects
  for all using (bucket_id = 'pdfs' and public.is_admin())
  with check (bucket_id = 'pdfs' and public.is_admin());

-- الطالب يرفع صورة تحويل في مجلد باسمه بس: receipts/<user_id>/...
drop policy if exists "receipts: student upload own folder" on storage.objects;
create policy "receipts: student upload own folder" on storage.objects
  for insert with check (
    bucket_id = 'receipts'
    and (storage.foldername(name))[1] = auth.uid()::text
  );
drop policy if exists "receipts: owner or admin read" on storage.objects;
create policy "receipts: owner or admin read" on storage.objects
  for select using (
    bucket_id = 'receipts'
    and ((storage.foldername(name))[1] = auth.uid()::text or public.is_admin())
  );

-- course-videos: فيديوهات الدروس المرفوعة (خاصة — قراءة بروابط موقّعة بس)
insert into storage.buckets (id, name, public)
values ('course-videos', 'course-videos', false)
on conflict (id) do nothing;

-- الأدمن بس هو اللي يقدر يرفع / يعدّل / يمسح
drop policy if exists "course-videos: admin write" on storage.objects;
create policy "course-videos: admin write" on storage.objects
  for all using (bucket_id = 'course-videos' and public.is_admin())
  with check (bucket_id = 'course-videos' and public.is_admin());

-- توليد رابط موقّع مسموح بس للأدمن، أو لمشترك فعّال في كورس الدرس (أو الشامل)، أو لأي حد لو الدرس مجاني
drop policy if exists "course-videos: enrolled or admin read" on storage.objects;
create policy "course-videos: enrolled or admin read" on storage.objects
  for select using (
    bucket_id = 'course-videos'
    and (
      public.is_admin()
      or exists (
        select 1 from public.lessons l
        where l.video_path = storage.objects.name
          and l.is_free
      )
      or exists (
        select 1
        from public.lessons l
        join public.subscriptions s on s.student_id = auth.uid()
        where l.video_path = storage.objects.name
          and s.status = 'active'
          and (s.expires_at is null or s.expires_at > now())
          and (s.is_bundle or s.course_id = l.course_id)
      )
    )
  );
