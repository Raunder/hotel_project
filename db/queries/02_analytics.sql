-- Аналитические запросы: загрузка, выручка, клиенты, услуги, иерархия.
--
-- Выполнение целиком: psql -f db/queries/02_analytics.sql

\set from_ts '2025-01-01 00:00:00+03'
\set to_ts   '2026-01-01 00:00:00+03'

-- A1. Загрузка номерного фонда по месяцам, %.
select date_trunc('month', d.day)::date          as month,
       round(avg(d.occupancy_pct), 2)            as avg_occupancy_pct,
       max(d.occupancy_pct)                      as peak_occupancy_pct
  from v_occupancy_daily d
 group by 1
 order by 1;

-- A2. Выручка по месяцам создания брони.
select month,
       bookings_count,
       revenue,
       avg_amount
  from v_revenue_monthly
 order by month;

-- A3. ADR — средняя стоимость проданного номеро-дня.
with per_room as (
    select br.price_at_booking,
           (b.check_out::date - b.check_in::date) as nights
      from booking_rooms br
      join bookings b on b.id = br.booking_id
     where b.status in ('confirmed', 'completed')
)
select round(sum(price_at_booking) / nullif(sum(nights), 0), 2) as adr
  from per_room;

-- A4. RevPAR — выручка на доступный номеро-день за период.
select round(
           sum(br.price_at_booking)::numeric
           / nullif(
               (select count(*) from rooms)
               * (:'to_ts'::date - :'from_ts'::date),
               0
           ),
           2
       ) as revpar
  from booking_rooms br
  join bookings b on b.id = br.booking_id
 where b.status in ('confirmed', 'completed')
   and b.check_in  >= :'from_ts'::timestamptz
   and b.check_out <= :'to_ts'::timestamptz;

-- A5. Топ-10 клиентов по сумме подтверждённых броней.
select username,
       phone,
       bookings_count,
       spent_total
  from v_client_loyalty
 order by spent_total desc
 limit 10;

-- A6. Доля отмен по месяцам.
select date_trunc('month', b.created_at)::date as month,
       count(*)                                as total,
       count(*) filter (where b.status = 'cancelled') as cancelled,
       round(100.0 * count(*) filter (where b.status = 'cancelled')
             / nullif(count(*), 0), 1)         as cancelled_pct
  from bookings b
 group by 1
 order by 1;

-- A7. Средняя длительность проживания по типам номеров.
select rt.name                                   as room_type,
       count(distinct b.id)                      as bookings,
       round(avg(b.check_out::date - b.check_in::date), 2) as avg_nights
  from booking_rooms br
  join bookings b on b.id = br.booking_id
  join rooms r on r.id = br.room_id
  join room_types rt on rt.id = r.room_type_id
 where b.status in ('confirmed', 'completed')
 group by rt.name
 order by avg_nights desc;

-- A8. Нагрузка по этажам: сколько раз номер бронировали.
select r.floor,
       count(distinct r.id) as rooms,
       count(br.id)         as booking_links
  from rooms r
  left join booking_rooms br on br.room_id = r.id
 group by r.floor
 order by r.floor;

-- A9. Номера без броней за период (потенциал для продаж).
select r.room_number, rt.name as room_type, r.status
  from rooms r
  join room_types rt on rt.id = r.room_type_id
 where not exists (
       select 1
         from booking_rooms br
         join bookings b on b.id = br.booking_id
        where br.room_id = r.id
          and b.status in ('pending', 'confirmed')
          and tstzrange(b.check_in, b.check_out, '[)')
              && tstzrange(:'from_ts'::timestamptz, :'to_ts'::timestamptz, '[)')
 )
 order by r.room_number;

-- A10. Доля услуг в выручке.
select name,
       times_ordered,
       total_quantity,
       revenue,
       round(100.0 * revenue / nullif(sum(revenue) over (), 0), 1) as share_pct
  from v_service_usage
 order by revenue desc;

-- A11. Иерархия типов номеров с числом броней (рекурсивный CTE).
with tree as (
    select * from fn_room_type_tree(null)
)
select t.depth,
       t.path,
       count(b.id) as bookings
  from tree t
  left join rooms r on r.room_type_id = t.id
  left join booking_rooms br on br.room_id = r.id
  left join bookings b on b.id = br.booking_id
 group by t.depth, t.path
 order by t.path;
