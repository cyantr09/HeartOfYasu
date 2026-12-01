-- market.sql 실행 후 실행. 5초마다 시장을 움직인다 (다시 실행하면 같은 이름의 예약이 갱신됨)
create extension if not exists pg_cron;
select cron.schedule('yasu-market-tick', '5 seconds', 'select public.market_tick()');
-- 5초 작업은 실행 기록이 빨리 쌓이므로 매시간 정리
select cron.schedule('yasu-cron-cleanup', '7 * * * *', $$delete from cron.job_run_details where start_time < now() - interval '3 hours'$$);

-- 시장을 멈추려면:  select cron.unschedule('yasu-market-tick');
