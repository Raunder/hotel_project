from django.db import migrations


# Уровень 2 эшелонированной защиты от овербукинга: ограничение проверяется в СУБД,
# поэтому оно действует и при обходе ORM (прямой SQL, админка, скрипты импорта).
#
# Ограничение межтабличное: сам интервал проживания хранится в bookings, а связь
# «бронь — номер» в booking_rooms, поэтому декларативный EXCLUDE на booking_rooms
# неприменим. Документация PostgreSQL (5.5.1) прямо предписывает в таком случае
# использовать триггер: пересечение интервалов проверяется функцией.
#
# Триггер сам по себе не устраняет состояние гонки при уровне изоляции READ COMMITTED:
# две параллельные транзакции не видят незафиксированные строки друг друга.
# Поэтому перед проверкой берётся advisory-блокировка транзакции по ключу номера
# (pg_advisory_xact_lock), что сериализует конкурирующие вставки для одного номера.
#
# Ошибка возбуждается с кодом 23P01 (exclusion_violation), который относится к классу
# целостностных нарушений, поэтому psycopg2/Django отображают его в IntegrityError,
# а ViewSet преобразует в HTTP 409 Conflict.

PREVENT_OVERBOOKING_SQL = """
CREATE OR REPLACE FUNCTION prevent_overbooking() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE
    v_check_in  timestamptz;
    v_check_out timestamptz;
    v_status    varchar(20);
    v_conflict  uuid;
BEGIN
    SELECT b.check_in, b.check_out, b.status
      INTO v_check_in, v_check_out, v_status
      FROM bookings b
     WHERE b.id = NEW.booking_id;

    -- Черновики и отменённые брони не занимают номер.
    IF v_status IS NULL
       OR v_status NOT IN ('pending', 'confirmed') THEN
        RETURN NEW;
    END IF;

    -- Сериализуем конкурирующие транзакции по конкретному номеру.
    PERFORM pg_advisory_xact_lock(hashtextextended(NEW.room_id::text, 0));

    SELECT b.id
      INTO v_conflict
      FROM booking_rooms br
      JOIN bookings b ON b.id = br.booking_id
     WHERE br.room_id = NEW.room_id
       AND br.id IS DISTINCT FROM NEW.id
       AND b.status IN ('pending', 'confirmed')
       AND tstzrange(b.check_in, b.check_out, '[)')
           && tstzrange(v_check_in, v_check_out, '[)')
     LIMIT 1;

    IF v_conflict IS NOT NULL THEN
        RAISE EXCEPTION
            'room % is already booked for the requested period '
            '(booking %)',
            NEW.room_id, v_conflict
            USING ERRCODE = '23P01',
                  CONSTRAINT = 'prevent_overbooking';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER prevent_overbooking_room
    BEFORE INSERT OR UPDATE OF room_id, booking_id ON booking_rooms
    FOR EACH ROW EXECUTE FUNCTION prevent_overbooking();

CREATE OR REPLACE FUNCTION prevent_overbooking_dates() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE
    v_conflict uuid;
BEGIN
    IF NEW.status NOT IN ('pending', 'confirmed') THEN
        RETURN NEW;
    END IF;

    -- Даты и статус не менялись — пересечения не изменились, проверка не нужна.
    IF TG_OP = 'UPDATE'
       AND NEW.status = OLD.status
       AND NEW.check_in = OLD.check_in
       AND NEW.check_out = OLD.check_out THEN
        RETURN NEW;
    END IF;

    -- Блокировки берутся в детерминированном порядке, чтобы исключить взаимные ожидания.
    PERFORM pg_advisory_xact_lock(hashtextextended(r.room_id::text, 0))
       FROM (SELECT DISTINCT br.room_id
               FROM booking_rooms br
              WHERE br.booking_id = NEW.id
              ORDER BY 1) r;

    SELECT other.booking_id
      INTO v_conflict
      FROM booking_rooms mine
      JOIN booking_rooms other
        ON other.room_id = mine.room_id
       AND other.booking_id <> NEW.id
      JOIN bookings ob ON ob.id = other.booking_id
     WHERE mine.booking_id = NEW.id
       AND ob.status IN ('pending', 'confirmed')
       AND tstzrange(ob.check_in, ob.check_out, '[)')
           && tstzrange(NEW.check_in, NEW.check_out, '[)')
     LIMIT 1;

    IF v_conflict IS NOT NULL THEN
        RAISE EXCEPTION
            'booking % overlaps with booking % for the same room',
            NEW.id, v_conflict
            USING ERRCODE = '23P01',
                  CONSTRAINT = 'prevent_overbooking';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER prevent_overbooking_booking
    BEFORE UPDATE OF check_in, check_out, status ON bookings
    FOR EACH ROW EXECUTE FUNCTION prevent_overbooking_dates();
"""

DROP_PREVENT_OVERBOOKING_SQL = """
DROP TRIGGER IF EXISTS prevent_overbooking_booking ON bookings;
DROP TRIGGER IF EXISTS prevent_overbooking_room ON booking_rooms;
DROP FUNCTION IF EXISTS prevent_overbooking_dates();
DROP FUNCTION IF EXISTS prevent_overbooking();
"""


class Migration(migrations.Migration):

    dependencies = [
        ('booking', '0002_alter_booking_options_booking_staff_and_more'),
    ]

    operations = [
        migrations.RunSQL(
            sql=PREVENT_OVERBOOKING_SQL,
            reverse_sql=DROP_PREVENT_OVERBOOKING_SQL,
        ),
    ]
