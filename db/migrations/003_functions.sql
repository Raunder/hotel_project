-- 003: функции и процедуры предметной области.
--
-- Все объекты идемпотентны (create or replace). Представления (004) от них
-- зависят, поэтому порядок применения: 003, затем 004.
--
-- Откат: см. обратный SQL в django-миграции 0005.

-- 1. Свободен ли номер на заданный период.
create or replace function fn_room_available(
    p_room_id uuid,
    p_period  tstzrange
) returns boolean
language sql
stable
as $$
    select not exists (
        select 1
          from booking_rooms br
          join bookings b on b.id = br.booking_id
         where br.room_id = p_room_id
           and b.status in ('pending', 'confirmed')
           and tstzrange(b.check_in, b.check_out, '[)') && p_period
    );
$$;

-- 2. Стоимость брони: номера по цене на момент бронирования плюс услуги.
create or replace function fn_booking_total(p_booking_id uuid)
returns numeric
language sql
stable
as $$
    select
        coalesce((
            select sum(br.price_at_booking)
              from booking_rooms br
             where br.booking_id = p_booking_id
        ), 0)
        +
        coalesce((
            select sum(s.price * bs.quantity)
              from booking_services bs
              join services s on s.id = bs.service_id
             where bs.booking_id = p_booking_id
        ), 0);
$$;

-- 3. Подтверждение брони: допустимые исходные статусы — draft и pending.
--    Проверку пересечения выполняет триггер, поэтому конфликт проявится
--    исключением 23P01 и откатит процедуру целиком.
create or replace procedure sp_confirm_booking(p_booking_id uuid)
language plpgsql
as $$
declare
    v_status varchar(20);
begin
    select status into v_status
      from bookings
     where id = p_booking_id
       for update;

    if not found then
        raise exception 'booking % not found', p_booking_id
            using errcode = 'P0002';
    end if;

    if v_status not in ('draft', 'pending') then
        raise exception 'booking % cannot be confirmed from status %',
            p_booking_id, v_status
            using errcode = 'P0001';
    end if;

    update bookings set status = 'confirmed' where id = p_booking_id;
end;
$$;

-- 4. Отмена брони. Завершённую бронь отменять нельзя.
create or replace procedure sp_cancel_booking(p_booking_id uuid)
language plpgsql
as $$
declare
    v_status varchar(20);
begin
    select status into v_status
      from bookings
     where id = p_booking_id
       for update;

    if not found then
        raise exception 'booking % not found', p_booking_id
            using errcode = 'P0002';
    end if;

    if v_status = 'completed' then
        raise exception 'booking % is already completed', p_booking_id
            using errcode = 'P0001';
    end if;

    if v_status = 'cancelled' then
        return;
    end if;

    update bookings set status = 'cancelled' where id = p_booking_id;
end;
$$;

-- 5. Загрузка номерного фонда за период, в процентах.
--    Считаются занятые номеро-ночи, а не строки броней.
create or replace function fn_occupancy(p_from date, p_to date)
returns numeric
language sql
stable
as $$
    with nights as (
        select d::date as night
          from generate_series(p_from::timestamp, p_to::timestamp - interval '1 day',
                               interval '1 day') as d
    ),
    rooms_total as (
        select count(*)::numeric as total from rooms
    ),
    occupied as (
        select count(*)::numeric as cnt
          from nights n
          join bookings b
            on b.status in ('pending', 'confirmed')
           and n.night >= b.check_in::date
           and n.night <  b.check_out::date
          join booking_rooms br on br.booking_id = b.id
    )
    select case
               when rt.total = 0 then 0
               when (select count(*) from nights) = 0 then 0
               else round(100.0 * o.cnt
                          / (rt.total * (select count(*) from nights)), 2)
           end
      from rooms_total rt, occupied o;
$$;

-- 6. Дерево типов номеров на произвольную глубину (рекурсивный CTE).
--    p_root = null  → строятся деревья от базовых типов.
create or replace function fn_room_type_tree(p_root uuid default null)
returns table (
    id uuid,
    name varchar,
    parent_type_id uuid,
    depth int,
    path text
)
language sql
stable
as $$
    with recursive tree as (
        select rt.id, rt.name, rt.parent_type_id, 0 as depth, rt.name::text as path
          from room_types rt
         where rt.id = p_root
            or (p_root is null and rt.parent_type_id is null)
        union all
        select child.id, child.name, child.parent_type_id,
               t.depth + 1,
               t.path || ' / ' || child.name
          from room_types child
          join tree t on child.parent_type_id = t.id
    )
    select id, name, parent_type_id, depth, path
      from tree
     order by path;
$$;
