"""Проверка триггера prevent_overbooking на реальном конфликте (с откатом)."""

import os
import sys
import uuid

import django

sys.path.insert(0, os.getcwd())
os.environ.setdefault('DJANGO_SETTINGS_MODULE', 'hotel_project.settings')
django.setup()

from django.db import connection, transaction  # noqa: E402

with connection.cursor() as cur:
    cur.execute('select tgname from pg_trigger where not tgisinternal order by 1')
    print('triggers:', [r[0] for r in cur.fetchall()])
    cur.execute("select proname from pg_proc where proname like 'prevent_overbooking%' order by 1")
    print('functions:', [r[0] for r in cur.fetchall()])
    cur.execute("""
        select br.room_id, b.check_in, b.check_out, b.client_id, b.status
          from booking_rooms br join bookings b on b.id = br.booking_id
         where b.status = 'confirmed'
         limit 1
    """)
    room_id, check_in, check_out, client_id, _status = cur.fetchone()
print(f'occupied room: {room_id} {check_in} -> {check_out}')

new_booking = uuid.uuid4()
try:
    with transaction.atomic():
        with connection.cursor() as cur:
            # Та же комната, тот же период — должно быть отвергнуто триггером.
            cur.execute(
                "insert into bookings "
                "(id, client_id, check_in, check_out, total_amount, status, created_at) "
                "values (%s, %s, %s, %s, 0, 'pending', now())",
                [new_booking, client_id, check_in, check_out],
            )
            cur.execute(
                "insert into booking_rooms (id, booking_id, room_id, price_at_booking) "
                "values (%s, %s, %s, 0)",
                [uuid.uuid4(), new_booking, room_id],
            )
    raise AssertionError('ТРИГГЕР НЕ СРАБОТАЛ: пересечение записано')
except AssertionError:
    raise
except Exception as exc:  # noqa: BLE001
    print('blocked by DB:', type(exc).__name__)
    print('sqlstate:', getattr(exc, 'pgcode', None))
    print('message:', str(exc).splitlines()[0][:150])

with connection.cursor() as cur:
    cur.execute('select count(*) from bookings')
    bookings = cur.fetchone()[0]
    cur.execute('select count(*) from booking_rooms')
    rooms = cur.fetchone()[0]
print(f'transaction rolled back: bookings={bookings}, booking_rooms={rooms}')
