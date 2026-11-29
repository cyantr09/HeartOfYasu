-- Supabase 대시보드 → SQL Editor 에 붙여 넣고 실행
create table if not exists public.profiles (
  user_id uuid primary key references auth.users (id) on delete cascade,
  data jsonb not null default '{}'::jsonb check (pg_column_size(data) < 20000),
  updated_at timestamptz not null default now()
);

-- 본인 기록만 읽고 쓸 수 있게 제한 (RLS)
alter table public.profiles enable row level security;

create policy "own profile select" on public.profiles
  for select to authenticated using ((select auth.uid()) = user_id);
create policy "own profile insert" on public.profiles
  for insert to authenticated with check ((select auth.uid()) = user_id);
create policy "own profile update" on public.profiles
  for update to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);

grant select, insert, update on public.profiles to authenticated;
