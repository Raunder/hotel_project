-- Сценарии сравнения планов: до индексов (сканирование) и после.
-- «До» имитируется отключением индексных сканирований у планировщика —
-- это стандартный способ показать вклад индекса без удаления объекта.

\echo '=== SCENARIO 1: availability check, WITHOUT index ==='
set enable_indexscan = off;
set enable_bitmapscan = off;
explain (analyze, buffers, costs off)
select exists (
    select 1
      from booking_rooms br
      join bookings b on b.id = br.booking_id
     where br.room_id = (select id from rooms where room_number = 'D05')
       and b.status in ('pending', 'confirmed')
       and tstzrange(b.check_in, b.check_out, '[)')
           && tstzrange('2026-03-01 14:00'::timestamptz,
                        '2026-03-03 12:00'::timestamptz)
);
reset enable_indexscan;
reset enable_bitmapscan;

\echo '=== SCENARIO 1: availability check, WITH index ==='
explain (analyze, buffers, costs off)
select exists (
    select 1
      from booking_rooms br
      join bookings b on b.id = br.booking_id
     where br.room_id = (select id from rooms where room_number = 'D05')
       and b.status in ('pending', 'confirmed')
       and tstzrange(b.check_in, b.check_out, '[)')
           && tstzrange('2026-03-01 14:00'::timestamptz,
                        '2026-03-03 12:00'::timestamptz)
);

\echo '=== SCENARIO 2: active bookings list, WITHOUT index ==='
set enable_indexscan = off;
set enable_bitmapscan = off;
explain (analyze, buffers, costs off)
select id, created_at
  from bookings
 where status in ('pending', 'confirmed')
 order by created_at desc
 limit 20;
reset enable_indexscan;
reset enable_bitmapscan;

\echo '=== SCENARIO 2: active bookings list, WITH index ==='
explain (analyze, buffers, costs off)
select id, created_at
  from bookings
 where status in ('pending', 'confirmed')
 order by created_at desc
 limit 20;

\echo '=== SCENARIO 3: client history, WITHOUT index ==='
set enable_indexscan = off;
set enable_bitmapscan = off;
explain (analyze, buffers, costs off)
select id, check_in, status
  from bookings
 where client_id = (select c.id
                      from clients c
                      join users u on u.id = c.user_id
                     where u.username = 'demo_client_007')
 order by created_at desc
 limit 10;
reset enable_indexscan;
reset enable_bitmapscan;

\echo '=== SCENARIO 3: client history, WITH index ==='
explain (analyze, buffers, costs off)
select id, check_in, status
  from bookings
 where client_id = (select c.id
                      from clients c
                      join users u on u.id = c.user_id
                     where u.username = 'demo_client_007')
 order by created_at desc
 limit 10;
