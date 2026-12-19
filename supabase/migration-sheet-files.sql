-- ACADEMIX — ملفات بنك أسئلة الشيتات (خاصة، تنزيل للمشتري بس وبعلامة مائية بالإيميل)
alter table public.sheets add column if not exists file_path text;

insert into storage.buckets (id, name, public)
values ('sheet-files', 'sheet-files', false)
on conflict (id) do update set public = false;

-- الأدمن يرفع ويعدّل ويمسح
drop policy if exists "sheet-files: admin write" on storage.objects;
create policy "sheet-files: admin write" on storage.objects
  for all using (bucket_id = 'sheet-files' and public.is_admin())
  with check (bucket_id = 'sheet-files' and public.is_admin());

-- التنزيل (رابط موقّع) للأدمن، أو لطالب دفع واتوافق له على نفس الشيت
-- مسار الملف: <sheet_key>/<filename>.pdf
drop policy if exists "sheet-files: buyer or admin read" on storage.objects;
create policy "sheet-files: buyer or admin read" on storage.objects
  for select using (
    bucket_id = 'sheet-files'
    and (
      public.is_admin()
      or exists (
        select 1 from public.payment_requests pr
        where pr.student_id = auth.uid()
          and pr.status = 'approved'
          and pr.sheet_key = (storage.foldername(name))[1]
      )
    )
  );
