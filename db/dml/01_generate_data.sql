-- Генератор демонстрационных данных: не менее 10 000 строк в основных таблицах.
--
-- Запуск: psql -f db/dml/01_generate_data.sql
-- Повторный запуск защищён проверкой: если демо-данные уже есть, скрипт
-- останавливается и просит выполнить 00_reset_demo.sql.
--
-- Интервалы строятся без пересечений по построению: шаг 4 дня при
-- длительности 2–4 дня, поэтому триггер проверки не отвергает вставки.
-- Именно это и позволяет загрузить объём, не отключая ограничения.

do $$
begin
    if exists (select 1 from users where username like 'demo_client_%') then
        raise exception 'Демо-данные уже загружены. Выполните 00_reset_demo.sql';
    end if;
end $$;

-- 1. Типы номеров
insert into room_types (id, name, base_price, capacity, parent_type_id)
values
    (gen_random_uuid(), 'Демо Стандарт', 4500, 2, null),
    (gen_random_uuid(), 'Демо Люкс',     9000, 3, null);

-- 2. Номера: 60 штук, каждый третий — люкс
insert into rooms (id, room_type_id, room_number, floor, status)
select gen_random_uuid(),
       rt.id,
       'D' || lpad(i::text, 2, '0'),
       2 + (i / 20),
       'available'
  from generate_series(1, 60) i
  join room_types rt
    on rt.name = case when i % 3 = 0 then 'Демо Люкс' else 'Демо Стандарт' end;

-- 3. Услуги
insert into services (id, name, price, is_active)
select gen_random_uuid(), 'Демо услуга ' || lpad(i::text, 2, '0'), 300 + i * 50, true
  from generate_series(1, 20) i;

-- 4. Пользователи-клиенты (пароль недоступен: '!' — unusable password)
insert into users (
    id, password, is_superuser, username, first_name, last_name,
    email, is_staff, is_active, date_joined
)
select gen_random_uuid(), '!', false,
       'demo_client_' || lpad(i::text, 3, '0'),
       'Клиент', 'Демо' || i,
       'demo' || i || '@example.com',
       false, true, now()
  from generate_series(1, 200) i;

-- 5. Профили клиентов
insert into clients (id, user_id, phone, loyalty_points)
select gen_random_uuid(), u.id,
       '+7 900 000-' || lpad((row_number() over (order by u.username))::text, 4, '0'),
       (row_number() over (order by u.username) * 7 % 500)::int
  from users u
 where u.username like 'demo_client_%';

-- 6. Слоты: 60 номеров × 171 интервал = 10 260 броней
create temporary table gen_slots as
select row_number() over ()      as rn,
       r.id                      as room_id,
       rt.base_price,
       (date '2025-01-01' + (n * 4))::timestamp as start_ts,
       2 + (n % 3)               as dur
  from rooms r
  join room_types rt on rt.id = r.room_type_id
 cross join generate_series(0, 170) n
 where r.room_number like 'D%';

-- 7. Брони с детерминированным распределением клиентов
create temporary table gen_bookings as
select gen_random_uuid()                       as booking_id,
       s.rn,
       s.room_id,
       s.base_price,
       cl.id                                   as client_id,
       s.start_ts + time '14:00'                    as check_in,
       s.start_ts + (s.dur * interval '1 day') + time '12:00' as check_out,
       fn_discount_percent(s.dur, cl.loyalty_points)           as discount_percent,
       round(s.base_price * s.dur
             * fn_discount_percent(s.dur, cl.loyalty_points) / 100.0, 2)  as discount_amount,
       round(s.base_price * s.dur
             * (1 - fn_discount_percent(s.dur, cl.loyalty_points) / 100.0), 2) as total_amount,
       case when s.rn % 17 = 0 then 'cancelled'
            when s.rn % 5  = 0 then 'pending'
            else 'confirmed' end               as status
  from gen_slots s
  join lateral (
        select id, loyalty_points
          from clients
         order by id
         offset (s.rn % (select count(*) from clients))
         limit 1
  ) cl on true;

insert into bookings (
    id, client_id, staff_id, check_in, check_out,
    total_amount, discount_percent, discount_amount, status, created_at
)
select booking_id, client_id, null, check_in, check_out,
       total_amount, discount_percent, discount_amount, status,
       check_in - interval '5 days'
  from gen_bookings;

insert into booking_rooms (id, booking_id, room_id, price_at_booking)
select gen_random_uuid(), booking_id, room_id, base_price
  from gen_bookings;

insert into booking_services (id, booking_id, service_id, quantity)
select gen_random_uuid(), gb.booking_id, sv.id, 1 + (gb.rn % 3)
  from gen_bookings gb
  join lateral (
        select id
          from services
         order by id
         offset (gb.rn % (select count(*) from services))
         limit 1
  ) sv on true
 where gb.rn % 10 < 3;

analyze bookings;
analyze booking_rooms;
analyze booking_services;
analyze audit_log;
analyze clients;
analyze rooms;

-- 8. Выравнивание итогов: сумма должна совпадать с fn_booking_total.
--    Скидка уменьшает только проживание, услуги прибавляются полностью.
update bookings b
   set discount_percent = d.pct,
       discount_amount  = round(fn_booking_room_total(b.id) * d.pct / 100.0, 2),
       total_amount     = round(
                              fn_booking_room_total(b.id) * (1 - d.pct / 100.0)
                              + fn_booking_services_total(b.id),
                              2
                          )
  from (
        select b2.id,
               fn_discount_percent(
                   greatest((b2.check_out::date - b2.check_in::date), 0),
                   coalesce(c.loyalty_points, 0)
               ) as pct
          from bookings b2
          left join clients c on c.id = b2.client_id
  ) d
 where b.id = d.id;

-- Временные таблицы живут до конца сессии; удаляем явно, чтобы скрипт
-- можно было выполнить повторно в том же подключении.
drop table if exists gen_bookings;
drop table if exists gen_slots;
