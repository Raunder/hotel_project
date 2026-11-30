-- 002: журнал аудита изменений.
--
-- Универсальная триггерная функция пишет в audit_log строку с прежним
-- и новым состоянием строки в формате JSONB. Триггер AFTER, чтобы запись
-- в журнал не влияла на исход операции.
--
-- Автор изменения фиксируется как пользователь СУБД (current_user), однако
-- приложение может передать прикладного пользователя через переменную
-- сессии app.current_user — она имеет приоритет.
--
-- Откат: drop trigger audit_bookings on bookings;
--        drop trigger audit_rooms on rooms;
--        drop function audit_row();

create or replace function audit_row() returns trigger
language plpgsql as $$
declare
    v_record_id text;
    v_actor     text;
begin
    if tg_op = 'DELETE' then
        v_record_id := old.id::text;
    else
        v_record_id := new.id::text;
    end if;

    v_actor := coalesce(
        nullif(current_setting('app.current_user', true), ''),
        current_user
    );

    insert into audit_log (
        table_name, record_id, operation, old_data, new_data,
        changed_by, transaction_id, changed_at
    )
    values (
        tg_table_name,
        v_record_id,
        tg_op,
        case when tg_op in ('UPDATE', 'DELETE') then to_jsonb(old) end,
        case when tg_op in ('INSERT', 'UPDATE') then to_jsonb(new) end,
        v_actor,
        txid_current(),
        now()
    );

    if tg_op = 'DELETE' then
        return old;
    end if;
    return new;
end;
$$;

drop trigger if exists audit_bookings on bookings;
create trigger audit_bookings
    after insert or update or delete on bookings
    for each row execute function audit_row();

drop trigger if exists audit_rooms on rooms;
create trigger audit_rooms
    after insert or update or delete on rooms
    for each row execute function audit_row();
