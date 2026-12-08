-- 007: единое правило расчёта стоимости брони.
--
-- Правило скидок (единственный источник истины — эта функция; приложение
-- вызывает её, а не дублирует формулу):
--   * длительность: от 3 ночей — 5 %, от 7 ночей — 10 %;
--   * лояльность: 1 % за каждые 100 баллов, но не более 10 %;
--   * суммарная скидка не превышает 20 %.
-- Скидка применяется ТОЛЬКО к стоимости проживания; услуги оплачиваются
-- полностью. Обоснование: услуги оказывают третьи лица и не зависят
-- от длительности проживания.
--
-- Откат: см. обратный SQL в django-миграции 0009.

create or replace function fn_discount_percent(p_nights int, p_loyalty_points int)
returns numeric
language sql
immutable
as $$
    select least(
        20.0,
        (case when coalesce(p_nights, 0) >= 7 then 10.0
              when coalesce(p_nights, 0) >= 3 then 5.0
              else 0.0 end)
        + least(10.0, floor(coalesce(p_loyalty_points, 0) / 100.0))
    );
$$;

-- Стоимость проживания: номеро-ночи по цене на момент бронирования.
create or replace function fn_booking_room_total(p_booking_id uuid)
returns numeric
language sql
stable
as $$
    with nights as (
        select greatest((b.check_out::date - b.check_in::date), 0) as n
          from bookings b
         where b.id = p_booking_id
    )
    select coalesce((
               select sum(br.price_at_booking)
                 from booking_rooms br
                where br.booking_id = p_booking_id
           ), 0) * (select n from nights);
$$;

-- Стоимость услуг.
create or replace function fn_booking_services_total(p_booking_id uuid)
returns numeric
language sql
stable
as $$
    select coalesce((
        select sum(s.price * bs.quantity)
          from booking_services bs
          join services s on s.id = bs.service_id
         where bs.booking_id = p_booking_id
    ), 0);
$$;

-- Стоимость до скидки: проживание плюс услуги.
create or replace function fn_booking_gross(p_booking_id uuid)
returns numeric
language sql
stable
as $$
    select fn_booking_room_total(p_booking_id) + fn_booking_services_total(p_booking_id);
$$;

-- Итоговая стоимость: скидка уменьшает только проживание,
-- услуги прибавляются полностью.
create or replace function fn_booking_total(p_booking_id uuid)
returns numeric
language sql
stable
as $$
    with info as (
        select (b.check_out::date - b.check_in::date) as nights,
               coalesce(c.loyalty_points, 0)          as points
          from bookings b
          left join clients c on c.id = b.client_id
         where b.id = p_booking_id
    )
    select round(
               fn_booking_room_total(p_booking_id)
                   * (1 - fn_discount_percent(info.nights, info.points) / 100.0)
               + fn_booking_services_total(p_booking_id),
               2
           )
      from info;
$$;

-- Карточка брони: показываем стоимость до скидки, скидку и итог.
-- Представление пересоздаётся: CREATE OR REPLACE VIEW не позволяет
-- переименовать или удалить существующий столбец (total_amount -> gross_amount).
drop view if exists v_booking_details;

create view v_booking_details as
select b.id,
       b.status,
       b.check_in,
       b.check_out,
       (b.check_out::date - b.check_in::date) as nights,
       fn_booking_gross(b.id)                 as gross_amount,
       b.discount_percent,
       b.discount_amount,
       b.total_amount,
       fn_booking_total(b.id)                 as calculated_total,
       u.username            as client_name,
       c.phone               as client_phone,
       count(distinct br.room_id)    as rooms_count,
       count(distinct bs.service_id) as services_count
  from bookings b
  join clients c on c.id = b.client_id
  join users u on u.id = c.user_id
  left join booking_rooms br on br.booking_id = b.id
  left join booking_services bs on bs.booking_id = b.id
 group by b.id, b.status, b.check_in, b.check_out,
          b.discount_percent, b.discount_amount, b.total_amount,
          u.username, c.phone;

-- Пересоздание представления снимает права, поэтому их нужно вернуть.
do $$
begin
    if exists (select 1 from pg_roles where rolname = 'hotel_readonly') then
        execute 'grant select on v_booking_details to hotel_readonly, hotel_staff, hotel_admin';
    end if;
end $$;
