-- 닉네임 + 랭킹. Supabase SQL Editor에 전체를 붙여 넣고 실행 (여러 번 실행해도 됨)
create table if not exists public.rankings (
  user_id uuid primary key references auth.users (id) on delete cascade,
  nickname text not null check (nickname ~ '^[가-힣A-Za-z0-9_]{2,12}$'),
  score bigint check (score between 0 and 1000000000),   -- 알바비를 뺀 투자 성과($)
  risk int check (risk between 0 and 100),
  title text check (char_length(title) <= 40),
  updated_at timestamptz not null default now()
);
-- 대소문자만 다른 닉네임도 중복 처리
create unique index if not exists rankings_nickname_key on public.rankings (lower(nickname));
-- 랭킹 숨기기 (닉네임은 계정에 계속 묶여 있음)
alter table public.rankings add column if not exists hidden boolean not null default false;

-- 닉네임 변경 금지. 관리자(대시보드)는 부적절한 닉네임을 고칠 수 있음
create or replace function public.lock_nickname() returns trigger language plpgsql set search_path = '' as $$
begin
  if new.nickname is distinct from old.nickname and current_user in ('anon', 'authenticated') then
    raise exception '닉네임은 변경할 수 없습니다.';
  end if;
  return new;
end $$;
drop trigger if exists rankings_lock_nickname on public.rankings;
create trigger rankings_lock_nickname before update on public.rankings
  for each row execute function public.lock_nickname();

create index if not exists rankings_score_idx on public.rankings (score desc);

alter table public.rankings enable row level security;

drop policy if exists "rankings read" on public.rankings;
drop policy if exists "rankings insert own" on public.rankings;
drop policy if exists "rankings update own" on public.rankings;
drop policy if exists "rankings delete own" on public.rankings;
create policy "rankings read" on public.rankings for select to anon, authenticated
  using (not hidden or (select auth.uid()) = user_id);
create policy "rankings insert own" on public.rankings for insert to authenticated with check ((select auth.uid()) = user_id);
create policy "rankings update own" on public.rankings for update to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
-- 삭제 정책 없음: 삭제 후 재등록으로 닉네임을 바꾸는 것을 막음

revoke all on public.rankings from anon, authenticated;
grant select on public.rankings to anon, authenticated;
grant insert, update on public.rankings to authenticated;
