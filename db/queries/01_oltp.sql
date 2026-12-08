-- OLTP-запросы приложения.
--
-- Параметры заданы через переменные psql, чтобы файл можно было выполнить
-- целиком: psql -f db/queries/01_oltp.sql

\set from_ts '2026-03-01 14:00:00+03'
\set to_ts   '2026-03-03 12:00:00+03'

-- Q1. Свободные номера заданного типа на период.
-- Используется в форме бронирования вместо полного перебора номеров.
select r.id,
       r.room_number,
       rt.name        as room_type,
       rt.base_price,
       rt.capacity
  from rooms r
  join room_types rt on rt.id = r.room_type_id
 where rt.name = 'Демо Стандарт'
   and r.status = 'available'
   and fn_room_available(
           r.id,
           tstzrange(:'from_ts'::timestamptz, :'to_ts'::timestamptz, '[)')
       )
 order by rt.base_price, r.room_number;

-- Q2. Карточка брони: клиент, номера, расчётная сумма.
-- Используется на экране деталей.
select d.id,
       d.status,
       d.client_name,
       d.client_phone,
       d.check_in,
       d.check_out,
       d.nights,
       d.total_amount,
       d.calculated_total,
       d.rooms_count,
       d.services_count
  from v_booking_details d
 order by d.check_in desc
 limit 10;

-- Q3. Свободен ли конкретный номер (быстрая проверка перед сохранением).
-- Уровень 1 защиты: окончательное решение принимает триггер.
select fn_room_available(
           (select id from rooms where room_number = 'D05'),
           tstzrange(:'from_ts'::timestamptz, :'to_ts'::timestamptz, '[)')
       ) as room_available;

-- Q4. История броней клиента с постраничной выдачей.
-- Сортировка совпадает с индексом idx_bookings_client_created.
select b.id,
       b.status,
       b.check_in,
       b.check_out,
       b.total_amount
  from bookings b
  join clients c on c.id = b.client_id
  join users u on u.id = c.user_id
 where u.username = 'demo_client_007'
 order by b.created_at desc
 limit 10 offset 0;

-- Q5. Активные брони с фильтрами и сортировкой.
-- Сортировка совпадает с частичным индексом idx_bookings_active_created.
select b.id,
       b.status,
       b.check_in,
       b.check_out,
       b.total_amount
  from bookings b
 where b.status in ('pending', 'confirmed')
   and b.check_in >= :'from_ts'::timestamptz
   and b.check_in <  :'to_ts'::timestamptz
 order by b.created_at desc
 limit 20;
