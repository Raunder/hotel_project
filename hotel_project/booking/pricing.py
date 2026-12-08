"""Расчёт стоимости бронирования.

Правило скидок хранится в базе (функция fn_discount_percent), чтобы не
дублировать формулу в Python и SQL. Приложение запрашивает процент у СУБД
и считает суммы.
"""

from decimal import Decimal, ROUND_HALF_UP

from django.db import connection

MONEY = Decimal('0.01')


def quantize(value):
    return Decimal(value).quantize(MONEY, rounding=ROUND_HALF_UP)


def discount_percent(nights, loyalty_points):
    """Возвращает процент скидки, рассчитанный правилом в базе."""
    with connection.cursor() as cursor:
        cursor.execute(
            'select fn_discount_percent(%s, %s)',
            [int(nights or 0), int(loyalty_points or 0)],
        )
        return Decimal(cursor.fetchone()[0])


def build_breakdown(check_in, check_out, rooms, services, client):
    """Считает разбивку стоимости.

    rooms    — список объектов Room;
    services — список пар (Service, quantity);
    client   — профиль клиента или None (тогда скидка только за длительность).
    """
    nights = max((check_out.date() - check_in.date()).days, 0)
    loyalty = getattr(client, 'loyalty_points', 0) if client else 0

    room_rows = []
    room_total = Decimal('0')
    for room in rooms:
        price = Decimal(room.room_type.base_price)
        room_total += price * nights
        room_rows.append({'room': room, 'price_per_night': price})

    service_rows = []
    services_total = Decimal('0')
    for service, quantity in services:
        amount = Decimal(service.price) * int(quantity)
        services_total += amount
        service_rows.append({
            'service': service,
            'quantity': int(quantity),
            'amount': quantize(amount),
        })

    gross = room_total + services_total
    percent = discount_percent(nights, loyalty)
    # Скидка уменьшает только проживание: услуги оплачиваются полностью.
    discount = quantize(room_total * percent / Decimal('100'))
    total = quantize(room_total - discount + services_total)

    return {
        'nights': nights,
        'room_price_per_night': room_rows[0]['price_per_night'] if len(room_rows) == 1 else None,
        'room_total': quantize(room_total),
        'services_total': quantize(services_total),
        'gross_amount': quantize(gross),
        'discount_percent': percent,
        'discount_amount': discount,
        'total_amount': total,
        'rooms': room_rows,
        'services': service_rows,
    }
