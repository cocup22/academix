-- ============================================================
-- ACADEMIX — الرفع المباشر لفيديوهات الدروس (Supabase Storage)
-- ============================================================
-- التنفيذ: من لوحة Supabase → SQL Editor → New query
-- انسخ الملف ده كاملاً والصقه واضغط Run (مرة واحدة بس).
-- بعدها الرفع من لوحة الأدمن (تبويب الدروس) هيشتغل على طول.
-- ملحوظة: الملف ده مش بيغيّر أي جدول أو سياسة موجودة،
-- بيضيف بس عمود video_path + bucket خاص + سياساته.
-- ============================================================

-- 1) عمود جديد في جدول الدروس: مسار ملف الفيديو داخل الـ bucket
--    مثال القيمة: <course_id>/<lesson_id>/1733920000000-lesson1.mp4
alter table public.lessons
  add column if not exists video_path text;

-- 2) bucket خاص (مش Public) للفيديوهات — القراءة بس بروابط موقّعة
insert into storage.buckets (id, name, public)
values ('course-videos', 'course-videos', false)
on conflict (id) do nothing;

-- 3) سياسات الـ Storage
-- الأدمن بس هو اللي يقدر يرفع / يعدّل / يمسح ملفات الفيديو
drop policy if exists "course-videos: admin write" on storage.objects;
create policy "course-videos: admin write" on storage.objects
  for all using (bucket_id = 'course-videos' and public.is_admin())
  with check (bucket_id = 'course-videos' and public.is_admin());

-- توليد رابط موقّع (وقراءة الملف) مسموح بس في الحالات دي:
--   • الأدمن
--   • أو طالب عنده اشتراك فعّال في الكورس بتاع الدرس (أو في الشامل)
--   • أو أي حد لو الدرس مجاني (نفس سلوك فيديو يوتيوب للدرس المجاني)
-- أي طالب مش مشترك هياخد 403 لما يحاول يولّد رابط — حتى لو عرف المسار.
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
