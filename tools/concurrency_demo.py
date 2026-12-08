"""Демонстрация двух сценариев конкурентного доступа.

Сценарий A: две одновременные попытки забронировать один номер на один период.
Сценарий B: одна транзакция переносит даты существующей брони, вторая в это же
время создаёт новую бронь на тот же номер и пересекающийся период.

Скрипт ожидает, что в каждом сценарии ровно одна транзакция завершится
ошибкой 23P01 (exclusion_violation), а вторая — успешно. Все изменения
откатываются или удаляются, база остаётся в исходном состоянии.

Запуск: .\\.venv\\Scripts\\python.exe tools/concurrency_demo.py
"""

import threading
import time
from datetime import datetime, timezone

import psycopg2

DSN = dict(dbname='hotel_db', user='postgres', host='localhost', port=5432)

HOLD_SECONDS = 1.5          # сколько первая транзакция держит блокировку
SECOND_DELAY = 0.3          # задержка второй транзакции, чтобы первой успеть войти


def connect():
    return psycopg2.connect(**DSN)


def new_booking(cur, client_id, room_id, check_in, check_out):
    cur.execute(
        """
        insert into bookings (id, client_id, check_in, check_out,
                              total_amount, status, created_at)
        values (gen_random_uuid(), %s, %s, %s, 1000, 'confirmed', now())
        returning id
        """,
        (client_id, check_in, check_out),
    )
    booking_id = cur.fetchone()[0]
    cur.execute(
        """
        insert into booking_rooms (id, booking_id, room_id, price_at_booking)
        values (gen_random_uuid(), %s, %s, 1000)
        """,
        (booking_id, room_id),
    )
    return booking_id


def describe(exc):
    return getattr(exc, 'pgcode', None) or type(exc).__name__


def scenario_insert_race(room_id, client_id, check_in, check_out):
    """Сценарий A: гонка двух вставок на один номер и период."""
    results = {}
    barrier = threading.Barrier(2)

    def worker(name, delay):
        conn = connect()
        started = time.perf_counter()
        try:
            barrier.wait()
            time.sleep(delay)
            with conn.cursor() as cur:
                booking_id = new_booking(cur, client_id, room_id, check_in, check_out)
            if name == 'A':
                time.sleep(HOLD_SECONDS)
            conn.commit()
            results[name] = {
                'status': 'ok',
                'booking': str(booking_id),
                'seconds': round(time.perf_counter() - started, 2),
            }
        except Exception as exc:  # noqa: BLE001
            conn.rollback()
            results[name] = {
                'status': 'error',
                'sqlstate': describe(exc),
                'seconds': round(time.perf_counter() - started, 2),
                'message': str(exc).splitlines()[0][:90],
            }
        finally:
            conn.close()

    threads = [
        threading.Thread(target=worker, args=('A', 0)),
        threading.Thread(target=worker, args=('B', SECOND_DELAY)),
    ]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join()

    created = results.get('A', {}).get('booking')
    if created:
        # Django не создаёт ON DELETE CASCADE в базе: каскад выполняет ORM,
        # поэтому при удалении через SQL дочерние строки удаляются явно.
        with connect() as conn, conn.cursor() as cur:
            cur.execute('delete from booking_rooms where booking_id = %s', (created,))
            cur.execute('delete from bookings where id = %s', (created,))
        results['cleanup'] = 'бронь A удалена'

    return results


def scenario_date_change_race(booking_id, room_id, client_id, original, shifted):
    """Сценарий B: перенос дат существующей брони против новой брони."""
    results = {}
    barrier = threading.Barrier(2)

    def mover():
        conn = connect()
        started = time.perf_counter()
        try:
            barrier.wait()
            with conn.cursor() as cur:
                cur.execute(
                    'update bookings set check_in = %s, check_out = %s where id = %s',
                    (shifted[0], shifted[1], booking_id),
                )
            time.sleep(HOLD_SECONDS)
            conn.commit()
            results['A'] = {'status': 'ok', 'seconds': round(time.perf_counter() - started, 2)}
        except Exception as exc:  # noqa: BLE001
            conn.rollback()
            results['A'] = {
                'status': 'error',
                'sqlstate': describe(exc),
                'seconds': round(time.perf_counter() - started, 2),
            }
        finally:
            conn.close()

    def inserter():
        conn = connect()
        started = time.perf_counter()
        try:
            barrier.wait()
            time.sleep(SECOND_DELAY)
            with conn.cursor() as cur:
                booking = new_booking(cur, client_id, room_id, shifted[0], shifted[1])
            conn.commit()
            results['B'] = {
                'status': 'ok',
                'booking': str(booking),
                'seconds': round(time.perf_counter() - started, 2),
            }
        except Exception as exc:  # noqa: BLE001
            conn.rollback()
            results['B'] = {
                'status': 'error',
                'sqlstate': describe(exc),
                'seconds': round(time.perf_counter() - started, 2),
                'message': str(exc).splitlines()[0][:90],
            }
        finally:
            conn.close()

    threads = [threading.Thread(target=mover), threading.Thread(target=inserter)]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join()

    # Возвращаем исходные даты и убираем возможную бронь B.
    with connect() as conn, conn.cursor() as cur:
        cur.execute(
            'update bookings set check_in = %s, check_out = %s where id = %s',
            (original[0], original[1], booking_id),
        )
        if results.get('B', {}).get('booking'):
            cur.execute('delete from booking_rooms where booking_id = %s',
                        (results['B']['booking'],))
            cur.execute('delete from bookings where id = %s',
                        (results['B']['booking'],))
    results['cleanup'] = 'даты возвращены, бронь B удалена' if results.get('B', {}).get('booking') \
        else 'даты возвращены'

    return results


def verdict(results):
    states = sorted(
        (name, value['status']) for name, value in results.items()
        if name in ('A', 'B')
    )
    ok = [s for s in states if s[1] == 'ok']
    failed = [s for s in states if s[1] == 'error']
    return len(ok) == 1 and len(failed) == 1


def cleanup_leftovers():
    """Удаляет брони, оставшиеся от прерванных прогонов демонстрации."""
    with connect() as conn, conn.cursor() as cur:
        cur.execute(
            """
            delete from booking_rooms
             where booking_id in (
                   select id from bookings
                    where total_amount = 1000
                      and check_in::date in (date '2027-06-01', date '2028-01-10')
             )
            """
        )
        cur.execute(
            """
            delete from bookings
             where total_amount = 1000
               and check_in::date in (date '2027-06-01', date '2028-01-10')
            """
        )


def main():
    cleanup_leftovers()

    with connect() as conn, conn.cursor() as cur:
        cur.execute(
            """
            select b.client_id, br.room_id
              from bookings b
              join booking_rooms br on br.booking_id = b.id
             where b.status = 'confirmed'
             order by b.id
             limit 1
            """
        )
        client_id, room_id = cur.fetchone()

    tz = timezone.utc
    check_in = datetime(2027, 6, 1, 11, 0, tzinfo=tz)
    check_out = datetime(2027, 6, 4, 9, 0, tzinfo=tz)

    print('Сценарий A: две одновременные вставки на один номер')
    print(f'  номер: {room_id}, период: {check_in:%d.%m.%Y} — {check_out:%d.%m.%Y}')
    result_a = scenario_insert_race(room_id, client_id, check_in, check_out)
    for name in ('A', 'B'):
        print(f'  {name}: {result_a[name]}')
    print(f'  итог: {"ожидаемо (одна вставка отклонена)" if verdict(result_a) else "НЕОЖИДАННО"}')
    print()

    with connect() as conn, conn.cursor() as cur:
        cur.execute(
            """
            select b.id, br.room_id, b.check_in, b.check_out, b.client_id
              from bookings b
              join booking_rooms br on br.booking_id = b.id
             where b.status = 'confirmed'
             order by b.id
             limit 1
            """
        )
        booking_id, room_id, old_in, old_out, client_id = cur.fetchone()

    shifted = (
        datetime(2028, 1, 10, 11, 0, tzinfo=tz),
        datetime(2028, 1, 13, 9, 0, tzinfo=tz),
    )

    print('Сценарий B: перенос дат существующей брони против новой брони')
    print(f'  бронь: {booking_id}, номер: {room_id}')
    print(f'  новые даты: {shifted[0]:%d.%m.%Y} — {shifted[1]:%d.%m.%Y}')
    result_b = scenario_date_change_race(
        booking_id, room_id, client_id, (old_in, old_out), shifted
    )
    for name in ('A', 'B'):
        print(f'  {name}: {result_b[name]}')
    print(f'  итог: {"ожидаемо (одна операция отклонена)" if verdict(result_b) else "НЕОЖИДАННО"}')

    ok = verdict(result_a) and verdict(result_b)
    print()
    print('РЕЗУЛЬТАТ:', 'оба сценария воспроизведены' if ok else 'сценарии не воспроизведены')
    raise SystemExit(0 if ok else 1)


if __name__ == '__main__':
    main()
