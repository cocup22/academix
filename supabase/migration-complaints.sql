-- جدول الشكاوى — شغّل الملف ده في Supabase Dashboard ← SQL Editor ← New query ← Run
create table if not exists public.complaints (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.profiles(id) on delete cascade,
  category text not null,
  message text not null,
  status text not null default 'open' check (status in ('open', 'in_progress', 'resolved')),
  created_at timestamptz not null default now()
);

alter table public.complaints enable row level security;

drop policy if exists "complaints: student insert own" on public.complaints;
create policy "complaints: student insert own" on public.complaints
  for insert with check (student_id = auth.uid());

drop policy if exists "complaints: read own or admin" on public.complaints;
create policy "complaints: read own or admin" on public.complaints
  for select using (student_id = auth.uid() or public.is_admin());

drop policy if exists "complaints: admin update" on public.complaints;
create policy "complaints: admin update" on public.complaints
  for update using (public.is_admin()) with check (public.is_admin());

grant select, insert, update on public.complaints to authenticated;
