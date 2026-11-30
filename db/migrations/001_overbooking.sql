-- 001: защита от овербукинга на уровне СУБД.
--
-- Ограничение межтабличное: интервал проживания хранится в bookings,
-- а связь «бронь — номер» в booking_rooms, поэтому декларативный EXCLUDE
-- неприменим (документация PostgreSQL, разд. 5.5.1).
--
-- Триггер сам по себе не устраняет гонку при READ COMMITTED, поэтому перед
-- проверкой берётся рекомендательная блокировка транзакции по ключу номера.
--
-- Откат: drop trigger prevent_overbooking_booking on bookings;
--        drop trigger prevent_overbooking_room on booking_rooms;
--        drop function prevent_overbooking_dates();
--        drop function prevent_overbooking();

create or replace function prevent_overbooking() returns trigger
language plpgsql as $$
declare
    v_check_in  timestamptz;
    v_check_out timestamptz;
    v_status    varchar(20);
    v_conflict  uuid;
begin
    select b.check_in, b.check_out, b.status
      into v_check_in, v_check_out, v_status
      from bookings b
     where b.id = new.booking_id;

    -- Черновики и отменённые брони не занимают номер.
    if v_status is null
       or v_status not in ('pending', 'confirmed') then
        return new;
    end if;

    -- Сериализуем конкурирующие транзакции по конкретному номеру.
    perform pg_advisory_xact_lock(hashtextextended(new.room_id::text, 0));

    select b.id
      into v_conflict
      from booking_rooms br
      join bookings b on b.id = br.booking_id
     where br.room_id = new.room_id
       and br.id is distinct from new.id
       and b.status in ('pending', 'confirmed')
       and tstzrange(b.check_in, b.check_out, '[)')
           && tstzrange(v_check_in, v_check_out, '[)')
     limit 1;

    if v_conflict is not null then
        raise exception
            'room % is already booked for the requested period (booking %)',
            new.room_id, v_conflict
            using errcode = '23P01',
                  constraint = 'prevent_overbooking';
    end if;

    return new;
end;
$$;

drop trigger if exists prevent_overbooking_room on booking_rooms;
create trigger prevent_overbooking_room
    before insert or update of room_id, booking_id on booking_rooms
    for each row execute function prevent_overbooking();

create or replace function prevent_overbooking_dates() returns trigger
language plpgsql as $$
declare
    v_conflict uuid;
begin
    if new.status not in ('pending', 'confirmed') then
        return new;
    end if;

    -- Даты и статус не менялись — пересечения не изменились.
    if tg_op = 'UPDATE'
       and new.status = old.status
       and new.check_in = old.check_in
       and new.check_out = old.check_out then
        return new;
    end if;

    -- Блокировки берутся в детерминированном порядке: без этого возможна
    -- взаимная блокировка двух транзакций.
    perform pg_advisory_xact_lock(hashtextextended(r.room_id::text, 0))
       from (select distinct br.room_id
               from booking_rooms br
              where br.booking_id = new.id
              order by 1) r;

    select other.booking_id
      into v_conflict
      from booking_rooms mine
      join booking_rooms other
        on other.room_id = mine.room_id
       and other.booking_id <> new.id
      join bookings ob on ob.id = other.booking_id
     where mine.booking_id = new.id
       and ob.status in ('pending', 'confirmed')
       and tstzrange(ob.check_in, ob.check_out, '[)')
           && tstzrange(new.check_in, new.check_out, '[)')
     limit 1;

    if v_conflict is not null then
        raise exception
            'booking % overlaps with booking % for the same room',
            new.id, v_conflict
            using errcode = '23P01',
                  constraint = 'prevent_overbooking';
    end if;

    return new;
end;
$$;

drop trigger if exists prevent_overbooking_booking on bookings;
create trigger prevent_overbooking_booking
    before update of check_in, check_out, status on bookings
    for each row execute function prevent_overbooking_dates();
