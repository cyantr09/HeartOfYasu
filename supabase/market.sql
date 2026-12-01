-- 야수 거래소 (가상 증시) 1단계. ranking.sql 실행 후, 전체를 SQL Editor에서 실행 (다시 실행해도 지갑·시세는 유지)
-- 시세 생성, 체결, 잔액은 전부 DB에서 처리한다. 브라우저는 아래 공개 함수만 호출할 수 있다.

create table if not exists public.market_stocks (
  symbol text primary key, name text not null, sector text not null, descr text not null,
  base numeric not null, price numeric not null check (price > 0),
  vol numeric not null,            -- 5초당 기본 변동폭
  trend numeric not null default 0, trend_left int not null default 0, sort int not null
);
create table if not exists public.market_state (
  id int primary key check (id = 1), tick bigint not null default 0, last_tick timestamptz not null default now()
);
create table if not exists public.market_ticks (symbol text not null references public.market_stocks, at timestamptz not null, price bigint not null, primary key (symbol, at));
create table if not exists public.market_candles (
  symbol text not null references public.market_stocks, at timestamptz not null,
  o bigint not null, h bigint not null, l bigint not null, c bigint not null, primary key (symbol, at)
);
create table if not exists public.market_news (id bigint generated always as identity primary key, at timestamptz not null default now(), kind text not null, headline text not null, symbol text);
-- 아래 두 표는 앞으로의 가격이 담겨 있으므로 아무에게도 공개하지 않는다
create table if not exists public.market_waves (id bigint generated always as identity primary key, symbol text not null, delay int not null, n int not null, step numeric not null);
create table if not exists public.market_chains (chain text primary key, stage int not null, due_tick bigint not null);

create table if not exists public.wallets (
  user_id uuid primary key references auth.users (id) on delete cascade,
  cash bigint not null check (cash >= 0), seed bigint not null, created_at timestamptz not null default now(), last_trade timestamptz
);
create table if not exists public.holdings (
  user_id uuid not null references public.wallets on delete cascade, symbol text not null references public.market_stocks,
  qty bigint not null check (qty > 0), cost bigint not null check (cost >= 0), primary key (user_id, symbol)
);
create table if not exists public.trades (
  id bigint generated always as identity primary key, user_id uuid not null references public.wallets on delete cascade,
  at timestamptz not null default now(), symbol text not null, side text not null, qty bigint not null, price bigint not null, fee bigint not null, pnl bigint
);
create index if not exists trades_user_idx on public.trades (user_id, id desc);

-- 직접 접근 전면 차단: 정책 없는 RLS + 권한 회수
do $$ declare t text; begin
  foreach t in array array['market_stocks','market_state','market_ticks','market_candles','market_news','market_waves','market_chains','wallets','holdings','trades'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
  end loop;
end $$;

insert into public.market_stocks (symbol, name, sector, descr, base, price, vol, sort) values
 ('GAPL','풋사과전자','IT','지루함이 최대 리스크인 우량주',100000,100000,0.0005,1),
 ('FIRE','불타는반도체','반도체','AI 테마의 심장. 자주 불타오름',250000,250000,0.0010,2),
 ('CHKN','치킨왕국','식품','불황에도 치킨은 팔린다',40000,40000,0.0006,3),
 ('GAME','야근게임즈','게임','신작 출시일이 곧 운명의 날',60000,60000,0.0011,4),
 ('ROCK','가즈아우주항공','우주','발사하면 상한가, 터지면...',80000,80000,0.0013,5),
 ('MUNG','멍멍코인','코인','펀더멘털 0, 짖는 소리 100',1000,1000,0.0020,6)
on conflict (symbol) do nothing;
insert into public.market_state (id) values (1) on conflict do nothing;

create or replace function public.market_gauss() returns numeric language sql volatile set search_path = '' as
$$ select (sqrt(-2 * ln(1 - random())) * cos(2 * pi() * random()))::numeric $$;

create or replace function public.market_post(p_kind text, p_headline text, p_symbol text) returns void language sql set search_path = '' as
$$ insert into public.market_news (kind, headline, symbol) values (p_kind, p_headline, p_symbol) $$;

-- 충격: jump는 뉴스와 같은 순간 반영(선점 불가), follow는 이후 여러 틱에 걸쳐 이어지거나(q 확률) 되돌아감
create or replace function public.market_shock(p_effects jsonb, p_jump numeric, p_follow numeric, p_q numeric) returns void language plpgsql set search_path = '' as $$
declare r record; v_cont numeric := case when random() < p_q then 1 else -1 end; v_n int := 8 + floor(random() * 17)::int; v_j numeric; v_f numeric;
begin
  for r in select key, value::numeric as w from jsonb_each_text(p_effects) loop
    v_j := p_jump * r.w * (0.6 + random()::numeric * 0.8);
    update public.market_stocks set price = price * (1 + greatest(-0.4, least(0.4, v_j))) where symbol = r.key;
    v_f := v_cont * p_follow * r.w * (0.5 + random()::numeric);
    if v_f <> 0 then insert into public.market_waves (symbol, delay, n, step) values (r.key, floor(random() * 3)::int, v_n, v_f / v_n); end if;
  end loop;
end $$;

-- 단발 뉴스. 상승/하락은 반반
create or replace function public.market_single_news() returns void language plpgsql set search_path = '' as $$
declare v jsonb; v_up boolean := random() < 0.5; v_rumor boolean := random() < 0.4; v_sign numeric; v_size numeric;
begin
  select e into v from jsonb_array_elements('[
   {"s":"GAPL","fx":{"GAPL":1},"size":0.014,"up":["풋사과전자 접는 폰 예약 폭주! 지갑도 반으로 접힘","풋사과전자, 대규모 자사주 매입 발표"],"down":["풋사과전자의 혁신: 케이스 색상 추가. 객석 침묵","풋사과전자 신제품, 주머니에서 손난로로 변신"]},
   {"s":"FIRE","fx":{"FIRE":1,"GAPL":0.25},"size":0.028,"up":["불타는반도체, 초대형 AI 칩 수주!","불타는반도체 CEO 새 조끼 착용, 객석 기립"],"down":["불타는반도체 공장, 이름값 하려다 화재 경보","\"AI는 거품\" 보고서에 반도체 흔들"]},
   {"s":"CHKN","fx":{"CHKN":1},"size":0.017,"up":["국가대표 연장전 확정! 치킨 주문 서버 마비","치킨왕국 신메뉴 \"월급맛 치킨\" 대박"],"down":["치킨왕국 닭다리 1개 실종 사건, 불매 조짐","치킨값 인상에 \"차라리 닭을 키우겠다\""]},
   {"s":"GAME","fx":{"GAME":1},"size":0.03,"up":["야근게임즈 신작 동시접속 폭발! 개발팀은 또 야근","야근게임즈, 해외 대형 퍼블리싱 계약"],"down":["야근게임즈 신작, 출시 5분 만에 긴급 점검","확률 0.0001% 아이템 논란에 유저 폭발"]},
   {"s":"ROCK","fx":{"ROCK":1},"size":0.036,"up":["가즈아우주항공 시험 발사 성공! 진짜로 가즈아","가즈아우주항공, 달 택배 사업 수주"],"down":["가즈아우주항공 발사체, 가즈아 하다가 도로 옴","발사 3초 전 \"충전기 안 꽂았다\" 발사 연기"]},
   {"s":"MUNG","fx":{"MUNG":1},"size":0.05,"up":["노필터 회장 새벽 3시에 \"멍!\" 게시. 코인 광란","멍멍코인 대형 거래소 상장설"],"down":["노필터 회장 \"사실 난 고양이파\"","멍멍코인 개발자, 지갑 들고 산책 나가 연락 두절설"]}
  ]'::jsonb) e order by random() limit 1;
  v_sign := case when v_up then 1 else -1 end; v_size := (v->>'size')::numeric;
  perform public.market_shock(v->'fx', v_sign * v_size * case when v_rumor then 0.4 else 0.75 end, v_sign * v_size * 0.4, case when v_rumor then 0.46 else 0.57 end);
  perform public.market_post(case when v_rumor then '찌라시' else '속보' end,
    (v->(case when v_up then 'up' else 'down' end))->>floor(random() * 2)::int, v->>'s');
end $$;

-- 이어지는 사건. 결말은 마지막 순간에 추첨하므로 DB에도 미리 저장되지 않는다
create or replace function public.market_chain_defs() returns jsonb language sql immutable set search_path = '' as $$ select '{
 "vest":{"s":"FIRE","fx":{"FIRE":1,"GAPL":0.2},"steps":["불타는반도체 CEO, 새 조끼를 3벌 샀다","CEO, 비밀 발표회장에 조끼 입고 입장하는 모습 포착"],
   "ends":[["초대형 계약 발표! 조끼는 승리의 갑옷이었다",0.07],["알고 보니 조끼 브랜드 광고 촬영이었다",-0.015],["발표 도중 데모 서버 폭발. 조끼에서 연기",-0.048],["계약은 사실이었다. 하지만 다들 알고 있었다 (재료 소멸)",-0.007]]},
 "meow":{"s":"MUNG","fx":{"MUNG":1},"steps":["노필터 회장 프로필 사진이 강아지로 바뀌었다","노필터 회장, 강아지 사료 회사 방문 목격"],
   "ends":[["\"멍멍코인으로 우주선 결제 받겠다\" 선언",0.15],["그냥 강아지를 입양한 것으로 밝혀짐",-0.04],["회장 계정 해킹이었다. 코인 패닉",-0.07],["발표는 했는데 고양이코인이었다",-0.04]]},
 "rocket":{"s":"ROCK","fx":{"ROCK":1,"FIRE":0.15},"steps":["가즈아우주항공 사옥, 새벽에도 불이 안 꺼진다","발사장 주변 도로 통제 시작"],
   "ends":[["발사 대성공! 직원들 단체로 눈물의 가즈아",0.10],["성공은 했는데 위성이 반대 방향을 보고 있다",-0.007],["카운트다운 1초에 중단. \"점심 먹고 합시다\"",-0.031],["발사체 공중분해. 주가도 함께",-0.062]]},
 "game":{"s":"GAME","fx":{"GAME":1},"steps":["야근게임즈 5년 묵은 대작, 출시일 공개설","야근게임즈 사옥 앞 커피차 12대 목격"],
   "ends":[["대작 등극! 서버가 즐거운 비명",0.085],["트레일러만 대작이었다",-0.06],["출시 또 연기. \"완성도를 위해\"",-0.032],["갓겜이지만 결제창이 먼저 뜬다 (평가 반반)",0.007]]}
}'::jsonb $$;

create or replace function public.market_chain_step() returns void language plpgsql set search_path = '' as $$
declare r record; d jsonb; v_end jsonb; v_move numeric; v_tick bigint;
begin
  select tick into v_tick from public.market_state where id = 1;
  for r in select * from public.market_chains where due_tick <= v_tick loop
    d := public.market_chain_defs() -> r.chain;
    if r.stage < jsonb_array_length(d->'steps') then
      -- 중간 단계: 기대감으로 흔들리지만 방향은 반반
      perform public.market_shock(d->'fx', (case when random() < 0.5 then 1 else -1 end) * 0.012, 0.01, 0.5);
      perform public.market_post(case when r.stage = 0 then '찌라시' else '목격담' end, '[연속] ' || (d->'steps'->>r.stage), d->>'s');
      update public.market_chains set stage = r.stage + 1, due_tick = v_tick + 12 + floor(random() * 24)::int where chain = r.chain;
    else
      v_end := d->'ends'->floor(random() * jsonb_array_length(d->'ends'))::int;
      v_move := (v_end->>1)::numeric;
      perform public.market_shock(d->'fx', v_move * 0.85, v_move * 0.2, 0.55);
      perform public.market_post('결말', '[결말] ' || (v_end->>0), d->>'s');
      delete from public.market_chains where chain = r.chain;
    end if;
  end loop;
end $$;

-- 장 운영 시간: 매일 한국 시간 08:00 ~ 24:00
create or replace function public.market_is_open(p_at timestamptz default clock_timestamp()) returns boolean
language sql stable set search_path = '' as
$$ select extract(hour from p_at at time zone 'Asia/Seoul') >= 8 $$;

-- 5초마다 한 번 실행. 사용자의 자산이나 보유 종목은 읽지 않는다
create or replace function public.market_tick() returns void language plpgsql set search_path = '' as $$
declare s record; w record; v_tick bigint; v_now timestamptz := clock_timestamp(); v_ret numeric; v_new numeric; v_p bigint; v_old numeric; v_chain text;
begin
  if not public.market_is_open() then return; end if;   -- 밤에는 아무것도 쓰지 않음
  if not pg_try_advisory_xact_lock(727001) then return; end if;
  update public.market_state set tick = tick + 1, last_tick = v_now where id = 1 returning tick into v_tick;

  if random() < 1.0 / 24 then perform public.market_single_news(); end if;       -- 평균 2분
  if random() < 1.0 / 300 then                                                  -- 연속 사건 (평균 25분)
    select k into v_chain from jsonb_object_keys(public.market_chain_defs()) k
      where k not in (select chain from public.market_chains) order by random() limit 1;
    if v_chain is not null and (select count(*) from public.market_chains) < 2 then
      insert into public.market_chains values (v_chain, 0, v_tick);
    end if;
  end if;
  perform public.market_chain_step();
  if random() < 1.0 / 4000 then                                                 -- 희귀 사건
    if random() < 0.5 then
      perform public.market_shock('{"GAPL":0.7,"FIRE":1.2,"CHKN":0.5,"GAME":1,"ROCK":1.3,"MUNG":1.8}', 0.06, 0.03, 0.55);
      perform public.market_post('대사건', '🌋 중앙은행 총재 "돈 풀겠다" 말실수 아닌 진심! 전 종목 폭등', null);
    else
      perform public.market_shock('{"GAPL":0.7,"FIRE":1.2,"CHKN":0.5,"GAME":1,"ROCK":1.3,"MUNG":1.8}', -0.06, -0.03, 0.55);
      perform public.market_post('대사건', '🌪️ 검은 화요일의 귀환! 전 종목 투매', null);
    end if;
  end if;

  for s in select * from public.market_stocks order by sort loop
    if s.trend_left <= 0 then
      s.trend_left := 24 + floor(random() * 120)::int;
      s.trend := (floor(random() * 3) - 1) * s.vol * (0.05 + random()::numeric * 0.12);
    end if;
    v_ret := s.trend + s.vol * public.market_gauss();
    for w in select * from public.market_waves where symbol = s.symbol loop
      if w.delay > 0 then update public.market_waves set delay = delay - 1 where id = w.id;
      else
        v_ret := v_ret + w.step;
        if w.n <= 1 then delete from public.market_waves where id = w.id; else update public.market_waves set n = n - 1 where id = w.id; end if;
      end if;
    end loop;
    v_old := s.price;
    v_new := v_old * (1 + greatest(-0.3, least(0.3, v_ret)));
    update public.market_stocks set price = v_new, trend = s.trend, trend_left = s.trend_left - 1 where symbol = s.symbol;
    -- 극단적인 가격은 되돌리지 않고 상장폐지·액면분할로 처리 (가격을 억지로 되돌리면 공짜 수익 구멍이 생김)
    select price into v_new from public.market_stocks where symbol = s.symbol;
    if v_new < s.base * 0.05 then
      insert into public.trades (user_id, symbol, side, qty, price, fee, pnl)
        select user_id, symbol, 'delist', qty, 0, 0, -cost from public.holdings where symbol = s.symbol;
      delete from public.holdings where symbol = s.symbol;
      delete from public.market_waves where symbol = s.symbol;
      delete from public.market_ticks where symbol = s.symbol;
      delete from public.market_candles where symbol = s.symbol;
      v_new := s.base;
      update public.market_stocks set price = v_new where symbol = s.symbol;
      perform public.market_post('대사건', '⚰️ ' || s.name || ' 상장폐지! 보유 주식은 휴지조각. 간판만 바꿔 재상장', s.symbol);
    elsif v_new > s.base * 5 then
      v_new := v_new / 5;
      update public.market_stocks set price = v_new where symbol = s.symbol;
      update public.holdings set qty = qty * 5 where symbol = s.symbol;
      update public.market_ticks set price = greatest(1, round(price / 5.0)) where symbol = s.symbol;
      update public.market_candles set o = round(o / 5.0), h = round(h / 5.0), l = round(l / 5.0), c = round(c / 5.0) where symbol = s.symbol;
      perform public.market_post('공시', '✂️ ' || s.name || ' 5대 1 액면분할. 보유 수량 5배, 가격은 1/5', s.symbol);
    end if;
    v_p := greatest(1, round(v_new));
    insert into public.market_ticks values (s.symbol, v_now, v_p) on conflict do nothing;
    insert into public.market_candles as c values (s.symbol, date_trunc('minute', v_now), v_p, v_p, v_p, v_p)
      on conflict (symbol, at) do update set h = greatest(c.h, excluded.c), l = least(c.l, excluded.c), c = excluded.c;
  end loop;

  -- 주가 → 반응 뉴스 (가격에는 영향 없음)
  if v_tick % 12 = 0 then
    for s in select m.symbol, m.name, m.price / t.price - 1 as ch, m.vol from public.market_stocks m
      cross join lateral (select price from public.market_ticks where symbol = m.symbol and at >= v_now - interval '5 minutes' order by at limit 1) t loop
      if abs(s.ch) > s.vol * 22 and not exists (select 1 from public.market_news where kind = '반응' and symbol = s.symbol and at > v_now - interval '15 minutes') then
        perform public.market_post('반응', case when s.ch > 0 then '🎉 ' || s.name || ' 급등에 개미 단톡방 축제. "내가 뭐랬어" (방금 탄 사람)'
          else '😱 ' || s.name || ' 급락에 단톡방 침묵. 방장은 이미 퇴장' end, s.symbol);
      end if;
    end loop;
  end if;

  if v_tick % 60 = 0 then   -- 보관 기간 정리
    delete from public.market_ticks where at < v_now - interval '1 hour';
    delete from public.market_candles where at < v_now - interval '14 days';
    delete from public.market_news where at < v_now - interval '3 days';
    delete from public.trades where at < v_now - interval '30 days';
  end if;
end $$;

-- ===== 브라우저가 호출하는 함수 =====
-- 화면용 데이터 한 번에 전달. p_after 이후의 시세만 보내 전송량을 줄인다
create or replace function public.market_snapshot(p_symbol text, p_mode text, p_after timestamptz default null, p_news_after bigint default 0)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := auth.uid(); v jsonb; v_series jsonb; v_wallet jsonb := null;
begin
  if p_mode = '1m' then
    select coalesce(jsonb_agg(jsonb_build_array(at, o, h, l, c) order by at), '[]') into v_series from
      (select * from public.market_candles where symbol = p_symbol and (p_after is null or at >= p_after) order by at desc limit 90) x;
  else
    select coalesce(jsonb_agg(jsonb_build_array(at, price) order by at), '[]') into v_series from
      (select * from public.market_ticks where symbol = p_symbol and (p_after is null or at > p_after) order by at desc limit 120) x;
  end if;
  if v_uid is not null then
    select jsonb_build_object('cash', w.cash, 'seed', w.seed,
      'holdings', coalesce((select jsonb_agg(jsonb_build_object('symbol', symbol, 'qty', qty, 'cost', cost)) from public.holdings where user_id = v_uid), '[]'),
      'trades', coalesce((select jsonb_agg(jsonb_build_array(at, symbol, side, qty, price, pnl) order by id desc) from
         (select * from public.trades where user_id = v_uid order by id desc limit 8) t), '[]'))
      into v_wallet from public.wallets w where w.user_id = v_uid;
  end if;
  select jsonb_build_object(
    'now', clock_timestamp(),
    'open', public.market_is_open(),
    'last_tick', (select last_tick from public.market_state where id = 1),
    'stocks', (select jsonb_agg(jsonb_build_object('symbol', m.symbol, 'name', m.name, 'sector', m.sector, 'descr', m.descr, 'price', round(m.price),
        'ref', coalesce((select o from public.market_candles c where c.symbol = m.symbol and c.at >= (select date_trunc('day', last_tick at time zone 'Asia/Seoul') at time zone 'Asia/Seoul' from public.market_state where id = 1) order by c.at limit 1), round(m.price))) order by m.sort)
      from public.market_stocks m),
    'series', v_series,
    'news', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'at', at, 'kind', kind, 'headline', headline, 'symbol', symbol) order by id desc), '[]')
      from (select * from public.market_news where id > p_news_after order by id desc limit 15) n),
    'wallet', v_wallet) into v;
  return v;
end $$;

-- 계정당 시드머니 1회 지급. 랭킹 닉네임이 있어야 참가 가능
create or replace function public.market_join() returns void language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception '로그인이 필요합니다'; end if;
  if not exists (select 1 from public.rankings where user_id = v_uid) then raise exception '닉네임을 먼저 만들어 주세요'; end if;
  insert into public.wallets (user_id, cash, seed) values (v_uid, 10000000, 10000000) on conflict (user_id) do nothing;
end $$;

-- 체결가는 서버의 현재 가격. 브라우저는 가격을 보낼 수 없다
create or replace function public.market_trade(p_symbol text, p_side text, p_qty bigint) returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := auth.uid(); w public.wallets; h public.holdings; v_price bigint; v_amount bigint; v_fee bigint; v_cost bigint; v_pnl bigint := null;
begin
  if v_uid is null then raise exception '로그인이 필요합니다'; end if;
  if not public.market_is_open() then raise exception '장 마감: 매일 08:00~24:00(한국 시간)에 거래할 수 있습니다'; end if;
  if p_side is null or p_side not in ('buy', 'sell') or p_qty is null or p_qty < 1 or p_qty > 10000000 then raise exception '잘못된 주문입니다'; end if;
  select * into w from public.wallets where user_id = v_uid for update;   -- 동시 주문은 차례로 처리
  if not found then raise exception '거래소에 먼저 참가해 주세요'; end if;
  if w.last_trade > clock_timestamp() - interval '1 second' then raise exception '주문이 너무 빠릅니다. 1초 후 다시 시도하세요'; end if;
  -- 시장이 멈춰 있으면 오래된 가격으로 거래할 수 없다
  if (select last_tick from public.market_state where id = 1) < clock_timestamp() - interval '30 seconds' then raise exception '장 점검 중입니다'; end if;
  select round(price) into v_price from public.market_stocks where symbol = p_symbol for share;
  if v_price is null then raise exception '없는 종목입니다'; end if;
  v_amount := v_price * p_qty; v_fee := ceil(v_amount * 0.001);
  select * into h from public.holdings where user_id = v_uid and symbol = p_symbol;
  if p_side = 'buy' then
    if v_amount + v_fee > w.cash then raise exception '현금이 부족합니다'; end if;
    update public.wallets set cash = cash - v_amount - v_fee, last_trade = clock_timestamp() where user_id = v_uid;
    insert into public.holdings as x values (v_uid, p_symbol, p_qty, v_amount + v_fee)
      on conflict (user_id, symbol) do update set qty = x.qty + excluded.qty, cost = x.cost + excluded.cost;
  else
    if h.qty is null or h.qty < p_qty then raise exception '보유 수량이 부족합니다'; end if;
    v_cost := case when p_qty = h.qty then h.cost else floor(h.cost::numeric * p_qty / h.qty) end;
    v_pnl := v_amount - v_fee - v_cost;
    update public.wallets set cash = cash + v_amount - v_fee, last_trade = clock_timestamp() where user_id = v_uid;
    if p_qty = h.qty then delete from public.holdings where user_id = v_uid and symbol = p_symbol;
    else update public.holdings set qty = qty - p_qty, cost = cost - v_cost where user_id = v_uid and symbol = p_symbol; end if;
  end if;
  insert into public.trades (user_id, symbol, side, qty, price, fee, pnl) values (v_uid, p_symbol, p_side, p_qty, v_price, v_fee, v_pnl);
  return jsonb_build_object('price', v_price, 'qty', p_qty, 'fee', v_fee, 'pnl', v_pnl);
end $$;

-- 순자산 랭킹. 지갑 원본과 계정 식별값은 내보내지 않는다
create or replace function public.market_leaderboard() returns jsonb language sql security definer stable set search_path = '' as $$
  with worth as (
    select w.user_id, r.nickname, r.hidden, w.seed,
      w.cash + coalesce((select sum(h.qty * round(m.price)) from public.holdings h join public.market_stocks m using (symbol) where h.user_id = w.user_id), 0) as net
    from public.wallets w join public.rankings r using (user_id)
  ), ranked as (select *, rank() over (order by net desc) as pos from worth where not hidden)
  select jsonb_build_object(
    'top', coalesce((select jsonb_agg(jsonb_build_object('pos', pos, 'nickname', nickname, 'net', net, 'seed', seed, 'me', user_id is not distinct from auth.uid()) order by pos, nickname)
       from (select * from ranked order by pos, nickname limit 30) t), '[]'),
    'me', (select jsonb_build_object('pos', pos, 'net', net) from ranked where user_id = auth.uid()),
    'players', (select count(*) from ranked))
$$;

select public.market_tick();

-- 함수 실행 권한. 회수와 부여를 한 블록으로 묶어 하나만 적용되는 일이 없게 한다
do $$ begin
  revoke execute on function public.market_gauss(), public.market_post(text,text,text), public.market_shock(jsonb,numeric,numeric,numeric),
    public.market_single_news(), public.market_chain_defs(), public.market_is_open(timestamptz), public.market_chain_step(), public.market_tick(),
    public.market_snapshot(text,text,timestamptz,bigint), public.market_join(), public.market_trade(text,text,bigint), public.market_leaderboard()
    from public, anon, authenticated;
  grant execute on function public.market_snapshot(text,text,timestamptz,bigint), public.market_leaderboard() to anon, authenticated;
  grant execute on function public.market_join(), public.market_trade(text,text,bigint) to authenticated;
end $$;
notify pgrst, 'reload schema';

-- 실행 결과: 네 칸이 모두 true면 정상
select
  has_function_privilege('anon', 'public.market_snapshot(text,text,timestamptz,bigint)', 'execute') as "구경_시세",
  has_function_privilege('anon', 'public.market_leaderboard()', 'execute') as "구경_랭킹",
  has_function_privilege('authenticated', 'public.market_trade(text,text,bigint)', 'execute') as "로그인_매매",
  not has_function_privilege('anon', 'public.market_tick()', 'execute') as "시장조작_차단";
