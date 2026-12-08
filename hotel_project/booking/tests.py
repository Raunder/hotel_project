import uuid
from datetime import datetime, timedelta

from django.db import IntegrityError, transaction
from django.test import TestCase
from django.urls import reverse
from django.utils import timezone
from rest_framework.test import APIClient

from .models import (
    Amenity,
    AuditLog,
    Booking,
    BookingRoom,
    Client,
    Room,
    RoomAmenity,
    RoomType,
    Service,
    User,
)


def make_user(username, is_staff=False, is_superuser=False):
    return User.objects.create_user(
        username=username,
        password='test-pass-12345',
        is_staff=is_staff,
        is_superuser=is_superuser,
    )


class BookingTestBase(TestCase):
    """Общее окружение: два клиента, сотрудник, два номера."""

    @classmethod
    def setUpTestData(cls):
        cls.room_type = RoomType.objects.create(
            name='Стандарт', base_price=5000, capacity=2
        )
        cls.room = Room.objects.create(
            room_type=cls.room_type, room_number='101', floor=1
        )
        cls.room2 = Room.objects.create(
            room_type=cls.room_type, room_number='102', floor=1
        )

        cls.staff_user = make_user('manager', is_staff=True)
        cls.client_user = make_user('client_one')
        cls.client_user2 = make_user('client_two')

        cls.client_profile = Client.objects.create(
            user=cls.client_user, phone='+7 900 000-00-01'
        )
        cls.client_profile2 = Client.objects.create(
            user=cls.client_user2, phone='+7 900 000-00-02'
        )

        cls.start = timezone.make_aware(datetime(2027, 3, 1, 14, 0))
        cls.end = cls.start + timedelta(days=2)

        cls.booking = Booking.objects.create(
            client=cls.client_profile,
            check_in=cls.start,
            check_out=cls.end,
            status='confirmed',
            total_amount=10000,
        )
        BookingRoom.objects.create(
            booking=cls.booking, room=cls.room, price_at_booking=5000
        )

    def api_client_for(self, user):
        client = APIClient()
        client.force_authenticate(user=user)
        return client


class OverbookingProtectionTests(BookingTestBase):
    """Уровень 2: ограничение целостности обеспечивается СУБД."""

    def test_trigger_rejects_overlapping_booking_room(self):
        """Пересечение по тому же номеру отвергается триггером, а не ORM."""
        conflicting = Booking.objects.create(
            client=self.client_profile2,
            check_in=self.start + timedelta(hours=3),
            check_out=self.end,
            status='pending',
            total_amount=1000,
        )

        with self.assertRaises(IntegrityError):
            with transaction.atomic():
                BookingRoom.objects.create(
                    booking=conflicting, room=self.room, price_at_booking=5000
                )

        self.assertEqual(
            BookingRoom.objects.filter(booking=conflicting).count(), 0
        )

    def test_adjacent_period_is_allowed(self):
        """Соседние интервалы не пересекаются: выезд = заезд следующей брони."""
        adjacent = Booking.objects.create(
            client=self.client_profile2,
            check_in=self.end,
            check_out=self.end + timedelta(days=1),
            status='pending',
            total_amount=1000,
        )
        BookingRoom.objects.create(
            booking=adjacent, room=self.room, price_at_booking=5000
        )
        self.assertEqual(BookingRoom.objects.filter(booking=adjacent).count(), 1)

    def test_other_room_same_period_is_allowed(self):
        """Тот же период, но другой номер — допустимо."""
        parallel = Booking.objects.create(
            client=self.client_profile2,
            check_in=self.start,
            check_out=self.end,
            status='pending',
            total_amount=1000,
        )
        BookingRoom.objects.create(
            booking=parallel, room=self.room2, price_at_booking=5000
        )
        self.assertEqual(BookingRoom.objects.filter(booking=parallel).count(), 1)

    def test_cancelled_booking_releases_room(self):
        """Отменённая бронь не занимает номер."""
        self.booking.status = 'cancelled'
        self.booking.save(update_fields=['status'])

        replacement = Booking.objects.create(
            client=self.client_profile2,
            check_in=self.start,
            check_out=self.end,
            status='pending',
            total_amount=1000,
        )
        BookingRoom.objects.create(
            booking=replacement, room=self.room, price_at_booking=5000
        )
        self.assertEqual(
            BookingRoom.objects.filter(booking=replacement).count(), 1
        )

    def test_status_change_to_confirmed_is_validated(self):
        """Перевод черновика в confirmed тоже проверяется (триггер на bookings)."""
        draft = Booking.objects.create(
            client=self.client_profile2,
            check_in=self.start + timedelta(hours=1),
            check_out=self.end,
            status='draft',
            total_amount=1000,
        )
        BookingRoom.objects.create(
            booking=draft, room=self.room, price_at_booking=5000
        )

        with self.assertRaises(IntegrityError):
            with transaction.atomic():
                draft.status = 'confirmed'
                draft.save(update_fields=['status'])

    def test_api_returns_409_on_overbooking(self):
        """Сквозной сценарий: POST пересекающейся брони → 409 Conflict."""
        client = self.api_client_for(self.staff_user)
        payload = {
            'client': str(self.client_profile2.id),
            'check_in': (self.start + timedelta(hours=1)).isoformat(),
            'check_out': self.end.isoformat(),
            'status': 'pending',
            'total_amount': '1000.00',
            'rooms': [{'room': str(self.room.id), 'price_at_booking': '5000.00'}],
        }

        response = client.post(reverse('booking-list'), payload, format='json')

        self.assertEqual(response.status_code, 409)
        self.assertIn('error', response.data)
        self.assertEqual(Booking.objects.count(), 1)


class AvailabilityCheckTests(BookingTestBase):
    """Уровень 1: предварительная проверка и корректная обработка часового пояса."""

    def test_reports_unavailable_for_overlap(self):
        client = self.api_client_for(self.staff_user)
        response = client.get(reverse('booking-check-availability'), {
            'check_in': self.start.isoformat(),
            'check_out': self.end.isoformat(),
            'room_id': str(self.room.id),
        })
        self.assertEqual(response.status_code, 200)
        self.assertFalse(response.data['available'])

    def test_reports_available_for_free_period(self):
        client = self.api_client_for(self.staff_user)
        free_start = self.end + timedelta(days=1)
        response = client.get(reverse('booking-check-availability'), {
            'check_in': free_start.isoformat(),
            'check_out': (free_start + timedelta(days=1)).isoformat(),
            'room_id': str(self.room.id),
        })
        self.assertEqual(response.status_code, 200)
        self.assertTrue(response.data['available'])

    def test_naive_datetime_is_interpreted_in_hotel_timezone(self):
        """Время без смещения считается локальным временем отеля, а не UTC.

        Бронь занимает 17:30–18:30 по Москве. Запрос «14:00–15:00» без
        смещения должен вернуть «свободно»; при ошибочной трактовке как UTC
        он превратился бы в 17:00–18:00 и дал бы ложный конфликт.
        """
        tz = timezone.get_current_timezone()
        busy_start = timezone.make_aware(datetime(2027, 5, 10, 17, 30), tz)
        busy_end = timezone.make_aware(datetime(2027, 5, 10, 18, 30), tz)

        busy = Booking.objects.create(
            client=self.client_profile2,
            check_in=busy_start,
            check_out=busy_end,
            status='confirmed',
            total_amount=500,
        )
        BookingRoom.objects.create(
            booking=busy, room=self.room2, price_at_booking=500
        )

        client = self.api_client_for(self.staff_user)
        response = client.get(reverse('booking-check-availability'), {
            'check_in': '2027-05-10T14:00',
            'check_out': '2027-05-10T15:00',
            'room_id': str(self.room2.id),
        })

        self.assertEqual(response.status_code, 200)
        self.assertTrue(response.data['available'])

    def test_invalid_datetime_format_returns_400(self):
        client = self.api_client_for(self.staff_user)
        response = client.get(reverse('booking-check-availability'), {
            'check_in': 'not-a-date',
            'check_out': '2027-05-10T15:00',
            'room_id': str(self.room.id),
        })
        self.assertEqual(response.status_code, 400)


class AccessControlTests(BookingTestBase):
    """Разграничение прав: клиент работает только со своими бронями."""

    def test_client_sees_only_own_bookings(self):
        # Бронь, принадлежащая другому клиенту: не должна попасть в выборку.
        foreign = Booking.objects.create(
            client=self.client_profile2,
            check_in=self.end + timedelta(days=3),
            check_out=self.end + timedelta(days=4),
            status='pending',
            total_amount=100,
        )
        own = Booking.objects.create(
            client=self.client_profile,
            check_in=self.end + timedelta(days=5),
            check_out=self.end + timedelta(days=6),
            status='pending',
            total_amount=100,
        )
        client = self.api_client_for(self.client_user)
        response = client.get(reverse('booking-list'))

        self.assertEqual(response.status_code, 200)
        ids = {item['id'] for item in response.data['results']}
        self.assertEqual(ids, {str(self.booking.id), str(own.id)})
        self.assertNotIn(str(foreign.id), ids)

    def test_staff_sees_all_bookings(self):
        client = self.api_client_for(self.staff_user)
        response = client.get(reverse('booking-list'))
        self.assertEqual(response.status_code, 200)
        self.assertEqual(len(response.data['results']), 1)

    def test_client_cannot_open_foreign_booking(self):
        client = self.api_client_for(self.client_user2)
        response = client.get(
            reverse('booking-detail', args=[self.booking.id])
        )
        self.assertEqual(response.status_code, 404)

    def test_client_books_for_himself_even_if_foreign_client_sent(self):
        client = self.api_client_for(self.client_user)
        payload = {
            'client': str(self.client_profile2.id),  # попытка брони на другого
            'check_in': (self.end + timedelta(days=10)).isoformat(),
            'check_out': (self.end + timedelta(days=11)).isoformat(),
            'status': 'pending',
            'total_amount': '500.00',
            'rooms': [{'room': str(self.room.id), 'price_at_booking': '500.00'}],
        }
        response = client.post(reverse('booking-list'), payload, format='json')

        self.assertEqual(response.status_code, 201)
        created = Booking.objects.get(id=response.data['id'])
        self.assertEqual(created.client_id, self.client_profile.id)

    def test_client_list_is_restricted_to_own_profile(self):
        client = self.api_client_for(self.client_user)
        response = client.get(reverse('client-list'))

        self.assertEqual(response.status_code, 200)
        self.assertEqual(len(response.data), 1)
        self.assertEqual(response.data[0]['id'], str(self.client_profile.id))

    def test_staff_sees_all_clients(self):
        client = self.api_client_for(self.staff_user)
        response = client.get(reverse('client-list'))
        self.assertEqual(len(response.data), 2)

    def test_anonymous_access_is_denied(self):
        response = APIClient().get(reverse('booking-list'))
        self.assertEqual(response.status_code, 401)


class BookingCreationTests(BookingTestBase):
    """Позитивные сценарии создания брони."""

    def test_staff_creates_booking_with_rooms(self):
        client = self.api_client_for(self.staff_user)
        payload = {
            'client': str(self.client_profile.id),
            'check_in': (self.end + timedelta(days=20)).isoformat(),
            'check_out': (self.end + timedelta(days=22)).isoformat(),
            'status': 'pending',
            'total_amount': '9000.00',
            'rooms': [{'room': str(self.room.id), 'price_at_booking': '4500.00'}],
        }
        response = client.post(reverse('booking-list'), payload, format='json')

        self.assertEqual(response.status_code, 201)
        created = Booking.objects.get(id=response.data['id'])
        self.assertEqual(created.booking_rooms.count(), 1)
        # Ответ отдаётся сериализатором чтения — с вложенными номерами.
        self.assertEqual(len(response.data['booking_rooms']), 1)

    def test_booking_without_rooms_is_rejected(self):
        client = self.api_client_for(self.staff_user)
        payload = {
            'client': str(self.client_profile.id),
            'check_in': (self.end + timedelta(days=30)).isoformat(),
            'check_out': (self.end + timedelta(days=31)).isoformat(),
            'status': 'pending',
            'total_amount': '100.00',
            'rooms': [],
        }
        response = client.post(reverse('booking-list'), payload, format='json')
        self.assertEqual(response.status_code, 400)
        self.assertIn('rooms', response.data)


class CurrentUserTests(BookingTestBase):
    def test_profile_payload_for_client(self):
        client = self.api_client_for(self.client_user)
        response = client.get(reverse('current-user'))

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.data['role'], 'client')
        self.assertIsNotNone(response.data['client_profile'])
        self.assertIsNone(response.data['staff_profile'])

    def test_role_for_staff(self):
        client = self.api_client_for(self.staff_user)
        response = client.get(reverse('current-user'))
        self.assertEqual(response.data['role'], 'staff')


class AmenityTests(BookingTestBase):
    """Третья связь «многие ко многим»: номер ↔ удобство."""

    def test_room_has_amenities(self):
        wifi = Amenity.objects.create(name='Wi-Fi')
        safe = Amenity.objects.create(name='Сейф')
        RoomAmenity.objects.create(room=self.room, amenity=wifi)
        RoomAmenity.objects.create(room=self.room, amenity=safe)

        self.assertEqual(self.room.amenities.count(), 2)
        self.assertEqual(wifi.rooms.count(), 1)
        self.assertIn('Wi-Fi', str(wifi))

    def test_duplicate_amenity_pair_is_rejected(self):
        wifi = Amenity.objects.create(name='Wi-Fi')
        RoomAmenity.objects.create(room=self.room, amenity=wifi)

        with self.assertRaises(IntegrityError):
            with transaction.atomic():
                RoomAmenity.objects.create(room=self.room, amenity=wifi)


class AuditLogTests(BookingTestBase):
    """Журнал аудита заполняется триггером БД, а не приложением."""

    def test_booking_insert_is_audited(self):
        AuditLog.objects.all().delete()

        booking = Booking.objects.create(
            client=self.client_profile,
            check_in=self.end + timedelta(days=30),
            check_out=self.end + timedelta(days=31),
            status='draft',
            total_amount=100,
        )

        row = AuditLog.objects.get(
            table_name='bookings', record_id=str(booking.id)
        )
        self.assertEqual(row.operation, 'INSERT')
        self.assertIsNone(row.old_data)
        self.assertEqual(row.new_data['status'], 'draft')
        self.assertIsNotNone(row.changed_at)
        self.assertIsNotNone(row.transaction_id)

    def test_booking_update_keeps_before_and_after(self):
        AuditLog.objects.all().delete()

        self.booking.status = 'cancelled'
        self.booking.save(update_fields=['status'])

        row = AuditLog.objects.filter(
            table_name='bookings', record_id=str(self.booking.id)
        ).latest('id')
        self.assertEqual(row.operation, 'UPDATE')
        self.assertEqual(row.old_data['status'], 'confirmed')
        self.assertEqual(row.new_data['status'], 'cancelled')

    def test_room_status_change_is_audited(self):
        AuditLog.objects.all().delete()

        self.room.status = 'maintenance'
        self.room.save(update_fields=['status'])

        row = AuditLog.objects.filter(
            table_name='rooms', record_id=str(self.room.id)
        ).latest('id')
        self.assertEqual(row.operation, 'UPDATE')
        self.assertEqual(row.new_data['status'], 'maintenance')
        self.assertEqual(row.old_data['status'], 'available')


class StatusTransitionTests(BookingTestBase):
    """Конечный автомат статусов: права и допустимые переходы."""

    def _booking(self, status, offset_days):
        start = self.end + timedelta(days=offset_days)
        booking = Booking.objects.create(
            client=self.client_profile,
            check_in=start,
            check_out=start + timedelta(days=2),
            status=status,
            total_amount=1000,
        )
        BookingRoom.objects.create(
            booking=booking, room=self.room, price_at_booking=5000
        )
        return booking

    def test_staff_confirms_pending(self):
        booking = self._booking('pending', 100)
        client = self.api_client_for(self.staff_user)

        response = client.post(f'/api/bookings/{booking.id}/confirm/')

        self.assertEqual(response.status_code, 200)
        booking.refresh_from_db()
        self.assertEqual(booking.status, 'confirmed')

    def test_client_cannot_confirm_own_booking(self):
        booking = self._booking('pending', 110)
        client = self.api_client_for(self.client_user)

        response = client.post(f'/api/bookings/{booking.id}/confirm/')

        self.assertEqual(response.status_code, 403)
        booking.refresh_from_db()
        self.assertEqual(booking.status, 'pending')

    def test_client_cancels_only_pending(self):
        pending = self._booking('pending', 120)
        confirmed = self._booking('confirmed', 130)
        client = self.api_client_for(self.client_user)

        ok = client.post(f'/api/bookings/{pending.id}/cancel/')
        denied = client.post(f'/api/bookings/{confirmed.id}/cancel/')

        self.assertEqual(ok.status_code, 200)
        self.assertEqual(denied.status_code, 409)
        pending.refresh_from_db()
        confirmed.refresh_from_db()
        self.assertEqual(pending.status, 'cancelled')
        self.assertEqual(confirmed.status, 'confirmed')

    def test_staff_cancels_completed_booking(self):
        booking = self._booking('completed', 140)
        client = self.api_client_for(self.staff_user)

        response = client.post(f'/api/bookings/{booking.id}/cancel/')

        self.assertEqual(response.status_code, 200)
        booking.refresh_from_db()
        self.assertEqual(booking.status, 'cancelled')

    def test_complete_requires_confirmed(self):
        confirmed = self._booking('confirmed', 150)
        pending = self._booking('pending', 160)
        client = self.api_client_for(self.staff_user)

        ok = client.post(f'/api/bookings/{confirmed.id}/complete/')
        denied = client.post(f'/api/bookings/{pending.id}/complete/')

        self.assertEqual(ok.status_code, 200)
        self.assertEqual(denied.status_code, 409)

    def test_patch_is_closed(self):
        booking = self._booking('pending', 170)
        client = self.api_client_for(self.staff_user)
        before = booking.total_amount

        response = client.patch(
            f'/api/bookings/{booking.id}/', {'total_amount': '1.00'}, format='json'
        )

        self.assertEqual(response.status_code, 405)
        booking.refresh_from_db()
        self.assertEqual(booking.total_amount, before)

    def test_transition_is_audited(self):
        booking = self._booking('pending', 180)
        AuditLog.objects.all().delete()
        client = self.api_client_for(self.staff_user)

        client.post(f'/api/bookings/{booking.id}/confirm/')

        row = AuditLog.objects.filter(
            table_name='bookings', record_id=str(booking.id)
        ).latest('id')
        self.assertEqual(row.old_data['status'], 'pending')
        self.assertEqual(row.new_data['status'], 'confirmed')


class PricingTests(BookingTestBase):
    """Стоимость считается сервером: тип номера, услуги, скидка."""

    def setUp(self):
        self.service_a = Service.objects.create(name='Завтрак', price=1000)
        self.service_b = Service.objects.create(name='Трансфер', price=2000)

    def _payload(self, nights=4):
        start = timezone.make_aware(datetime(2027, 3, 1, 14, 0))
        return {
            'client': str(self.client_profile.id),
            'room': str(self.room.id),
            'check_in': start.isoformat(),
            'check_out': (start + timedelta(days=nights)).isoformat(),
            'services': [
                {'service': str(self.service_a.id), 'quantity': 2},
                {'service': str(self.service_b.id), 'quantity': 1},
            ],
        }

    def test_discount_rule(self):
        from .pricing import discount_percent

        self.assertEqual(float(discount_percent(2, 0)), 0.0)
        self.assertEqual(float(discount_percent(3, 0)), 5.0)
        self.assertEqual(float(discount_percent(7, 0)), 10.0)
        self.assertEqual(float(discount_percent(7, 500)), 15.0)
        self.assertEqual(float(discount_percent(30, 2000)), 20.0)

    def test_quote_returns_breakdown(self):
        client = self.api_client_for(self.staff_user)
        response = client.post(reverse('booking-quote'), self._payload(), format='json')

        self.assertEqual(response.status_code, 200)
        # 4 ночи × 5000 = 20000 проживание, услуги 1000×2 + 2000 = 4000
        self.assertEqual(float(response.data['nights']), 4)
        self.assertEqual(float(response.data['room_total']), 20000)
        self.assertEqual(float(response.data['services_total']), 4000)
        self.assertEqual(float(response.data['gross_amount']), 24000)
        # 4 ночи дают 5 % на проживание: 1000; услуги без скидки
        self.assertEqual(float(response.data['discount_percent']), 5)
        self.assertEqual(float(response.data['discount_amount']), 1000)
        self.assertEqual(float(response.data['total_amount']), 23000)

    def test_quote_rejects_reversed_dates(self):
        client = self.api_client_for(self.staff_user)
        payload = self._payload()
        payload['check_out'] = payload['check_in']
        response = client.post(reverse('booking-quote'), payload, format='json')
        self.assertEqual(response.status_code, 400)

    def test_create_ignores_client_supplied_price(self):
        """Клиент не может подменить стоимость: цена берётся из типа номера."""
        client = self.api_client_for(self.staff_user)
        payload = self._payload()
        payload['total_amount'] = '1.00'
        payload['rooms'] = [
            {'room': str(self.room.id), 'price_at_booking': '1.00'}
        ]

        response = client.post(reverse('booking-list'), payload, format='json')

        self.assertEqual(response.status_code, 201)
        booking = Booking.objects.get(id=response.data['id'])
        self.assertEqual(float(booking.total_amount), 23000)
        self.assertEqual(float(booking.discount_percent), 5)
        self.assertEqual(float(booking.discount_amount), 1000)

        room_row = booking.booking_rooms.get()
        self.assertEqual(float(room_row.price_at_booking), 5000)  # цена за ночь

    def test_services_endpoint_returns_only_active(self):
        Service.objects.create(name='Архивная услуга', price=100, is_active=False)
        client = self.api_client_for(self.staff_user)

        response = client.get(reverse('service-list'))

        self.assertEqual(response.status_code, 200)
        names = [item['name'] for item in response.data]
        self.assertIn('Завтрак', names)
        self.assertNotIn('Архивная услуга', names)
