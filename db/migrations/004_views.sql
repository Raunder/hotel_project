-- 004: представления для отчётности и диагностики.
--
-- Создаются после 003, поскольку часть представлений использует функции.
--
-- Откат: см. обратный SQL в django-миграции 0005.

-- 1. Доступность номеров: до какого момента номер занят.
create or replace view v_room_availability as
select r.id            as room_id,
       r.room_number,
       rt.name         as room_type,
       r.floor,
       r.status,
       coalesce((
           select min(b.check_out)
             from booking_rooms br
             join bookings b on b.id = br.booking_id
            where br.room_id = r.id
              and b.status in ('pending', 'confirmed')
              and b.check_out > now()
       ), now())       as free_from
  from rooms r
  join room_types rt on rt.id = r.room_type_id;

-- 2. Карточка брони с клиентом, числом номеров и расчётной суммой.
create or replace view v_booking_details as
select b.id,
       b.status,
       b.check_in,
       b.check_out,
       (b.check_out::date - b.check_in::date) as nights,
       b.total_amount,
       u.username            as client_name,
       c.phone               as client_phone,
       count(distinct br.room_id)    as rooms_count,
       count(distinct bs.service_id) as services_count,
       fn_booking_total(b.id)        as calculated_total
  from bookings b
  join clients c on c.id = b.client_id
  join users u on u.id = c.user_id
  left join booking_rooms br on br.booking_id = b.id
  left join booking_services bs on bs.booking_id = b.id
 group by b.id, b.status, b.check_in, b.check_out, b.total_amount,
          u.username, c.phone;

-- 3. Загрузка по дням: сколько номеров занято и процент загрузки.
create or replace view v_occupancy_daily as
select (b.check_in::date + gs.n)          as day,
       count(distinct br.room_id)         as rooms_busy,
       (select count(*) from rooms)       as rooms_total,
       round(100.0 * count(distinct br.room_id)
             / nullif((select count(*) from rooms), 0), 2) as occupancy_pct
  from bookings b
  join booking_rooms br on br.booking_id = b.id
  cross join generate_series(
      0, (b.check_out::date - b.check_in::date) - 1
  ) as gs(n)
 where b.status in ('pending', 'confirmed')
 group by 1;

-- 4. Выручка по месяцам создания брони.
create or replace view v_revenue_monthly as
select date_trunc('month', b.created_at)::date as month,
       count(*)                               as bookings_count,
       sum(b.total_amount)                    as revenue,
       round(avg(b.total_amount), 2)           as avg_amount
  from bookings b
 where b.status in ('confirmed', 'completed')
 group by 1;

-- 5. Клиенты: активность и накопленная сумма.
create or replace view v_client_loyalty as
select c.id,
       u.username,
       c.phone,
       c.loyalty_points,
       count(b.id)  as bookings_count,
       coalesce(sum(b.total_amount)
                filter (where b.status in ('confirmed', 'completed')), 0)
                    as spent_total
  from clients c
  join users u on u.id = c.user_id
  left join bookings b on b.client_id = c.id
 group by c.id, u.username, c.phone, c.loyalty_points;

-- 6. Нагрузка сотрудников.
create or replace view v_staff_workload as
select s.id,
       u.username,
       s.position,
       count(b.id) as bookings_count,
       count(b.id) filter (where b.status = 'confirmed') as confirmed_count
  from staff s
  join users u on u.id = s.user_id
  left join bookings b on b.staff_id = s.id
 group by s.id, u.username, s.position;

-- 7. Востребованность услуг и выручка по ним.
create or replace view v_service_usage as
select s.id,
       s.name,
       s.price,
       coalesce(count(bs.id), 0)                as times_ordered,
       coalesce(sum(bs.quantity), 0)            as total_quantity,
       coalesce(sum(bs.quantity * s.price), 0)  as revenue
  from services s
  left join booking_services bs on bs.service_id = s.id
 group by s.id, s.name, s.price;

-- 8. Читаемый журнал аудита: статусы до и после изменения.
create or replace view v_audit_journal as
select a.id,
       a.changed_at,
       a.table_name,
       a.operation,
       a.record_id,
       a.changed_by,
       a.old_data ->> 'status' as old_status,
       a.new_data ->> 'status' as new_status
  from audit_log a;

-- 9. Диагностика: пересечения, которых не должно быть.
--    При корректной работе триггеров представление пусто.
create or replace view v_booking_conflicts as
select r.room_number,
       b1.id as booking_a,
       b2.id as booking_b,
       b1.check_in  as a_check_in,
       b1.check_out as a_check_out,
       b2.check_in  as b_check_in,
       b2.check_out as b_check_out
  from booking_rooms br1
  join bookings b1 on b1.id = br1.booking_id
  join booking_rooms br2
    on br2.room_id = br1.room_id
   and br2.booking_id <> br1.booking_id
  join bookings b2 on b2.id = br2.booking_id
  join rooms r on r.id = br1.room_id
 where b1.status in ('pending', 'confirmed')
   and b2.status in ('pending', 'confirmed')
   and tstzrange(b1.check_in, b1.check_out, '[)')
       && tstzrange(b2.check_in, b2.check_out, '[)');
