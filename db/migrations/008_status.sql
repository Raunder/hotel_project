-- 008: конечный автомат статусов брони.
--
-- Правило (единственный источник истины — функция fn_transition_allowed):
--   draft     -> pending, confirmed, cancelled   (сотрудник)
--   pending   -> confirmed, cancelled            (сотрудник)
--   pending   -> cancelled                        (клиент, своя бронь)
--   confirmed -> completed, cancelled             (сотрудник)
--   completed -> cancelled                        (сотрудник)
--   cancelled -> (конечное состояние)
--
-- Сотрудник может отменить бронь в любом состоянии; клиент — только
-- в состоянии pending. Повторный перевод в текущий статус — не ошибка.
--
-- Откат: см. обратный SQL в django-миграции 0010.

create or replace function fn_transition_allowed(
    p_from varchar,
    p_to varchar,
    p_is_staff boolean
) returns boolean
language sql
immutable
as $$
    select case
        when p_from = p_to then true
        when p_to = 'cancelled' then
            coalesce(p_is_staff, false) or p_from = 'pending'
        when p_to = 'confirmed' then
            coalesce(p_is_staff, false) and p_from in ('draft', 'pending')
        when p_to = 'completed' then
            coalesce(p_is_staff, false) and p_from = 'confirmed'
        else false
    end;
$$;

-- Меняет статус под блокировкой строки, чтобы две параллельные команды
-- не переписали статус друг друга.
create or replace procedure sp_change_booking_status(
    p_booking_id uuid,
    p_to varchar,
    p_is_staff boolean
)
language plpgsql
as $$
declare
    v_from varchar(20);
begin
    select status into v_from
      from bookings
     where id = p_booking_id
       for update;

    if not found then
        raise exception 'booking % not found', p_booking_id
            using errcode = 'P0002';
    end if;

    if v_from = p_to then
        return;
    end if;

    if not fn_transition_allowed(v_from, p_to, p_is_staff) then
        raise exception 'transition % -> % is not allowed', v_from, p_to
            using errcode = 'P0001';
    end if;

    update bookings set status = p_to where id = p_booking_id;
end;
$$;

-- Старые точечные процедуры заменены одной: держать две реализации правила
-- нельзя, они разойдутся при первом изменении.
drop procedure if exists sp_confirm_booking(uuid);
drop procedure if exists sp_cancel_booking(uuid);
