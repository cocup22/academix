-- إضافة الفرقة الدراسية لبروفايل الطالب + تحديث trigger إنشاء البروفايل
-- شغّل الملف ده في Supabase Dashboard ← SQL Editor ← New query ← Run

alter table public.profiles add column if not exists academic_year text;

create or replace function public.handle_new_user()
returns trigger as $$
begin
  insert into public.profiles (id, email, full_name, phone, academic_year)
  values (
    new.id,
    new.email,
    coalesce(new.raw_user_meta_data->>'full_name', ''),
    coalesce(new.raw_user_meta_data->>'phone', ''),
    new.raw_user_meta_data->>'academic_year'
  )
  on conflict (id) do nothing;
  return new;
end;
$$ language plpgsql security definer;

-- تعبئة الفرقة للحسابات اللي اتسجلت قبل التحديث (من بيانات التسجيل)
update public.profiles p
set academic_year = u.raw_user_meta_data->>'academic_year'
from auth.users u
where p.id = u.id
  and p.academic_year is null
  and u.raw_user_meta_data->>'academic_year' is not null;
