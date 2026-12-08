from django.db import DatabaseError, IntegrityError, connection, transaction
from django.db.models import Q
from django.utils import timezone
from django.utils.dateparse import parse_datetime
from django_filters.rest_framework import DjangoFilterBackend
from rest_framework import filters, permissions, status, viewsets
from rest_framework.decorators import action
from rest_framework.exceptions import PermissionDenied
from rest_framework.response import Response
from rest_framework.views import APIView

from .models import Booking, Client, Room, Service, Staff
from .permissions import IsStaffOrOwner
from .pricing import build_breakdown
from .serializers import (
    BookingCreateSerializer,
    BookingSerializer,
    ClientSimpleSerializer,
    QuoteSerializer,
    RoomSimpleSerializer,
    ServiceSerializer,
)

# Статусы, при которых бронь занимает номер. Должны совпадать с условиями
# в триггере БД prevent_overbooking (миграция 0003).
ACTIVE_BOOKING_STATUSES = ('pending', 'confirmed')


class BookingViewSet(viewsets.ModelViewSet):
    """ViewSet для управления бронированиями с фильтрацией и пагинацией."""

    permission_classes = [permissions.IsAuthenticated, IsStaffOrOwner]

    # Изменение данных — только через явные действия (confirm/cancel/complete)
    # и создание. PATCH/PUT/DELETE закрыты: иначе можно подменить сумму
    # или статус в обход правил.
    http_method_names = ['get', 'post', 'head', 'options']

    queryset = Booking.objects.all().select_related(
        'client__user', 'staff__user'
    ).prefetch_related('booking_rooms__room', 'booking_services__service')

    # Фильтрация
    filter_backends = [DjangoFilterBackend, filters.SearchFilter, filters.OrderingFilter]
    filterset_fields = ['status', 'client']
    search_fields = ['client__user__username', 'id']
    ordering_fields = ['check_in', 'check_out', 'total_amount', 'created_at']
    ordering = ['-created_at']

    def get_queryset(self):
        """Клиент видит только собственные брони, сотрудник — все."""
        queryset = super().get_queryset()
        user = self.request.user
        if user.is_staff:
            return queryset
        return queryset.filter(client__user=user)

    def get_serializer_class(self):
        if self.action == 'create':
            return BookingCreateSerializer
        return BookingSerializer

    def perform_create(self, serializer):
        """Клиент может бронировать только от своего имени."""
        user = self.request.user
        if user.is_staff:
            serializer.save()
            return

        client_profile = getattr(user, 'client_profile', None)
        if client_profile is None:
            raise PermissionDenied(
                'У пользователя нет профиля клиента, бронирование невозможно.'
            )
        serializer.save(client=client_profile)

    @staticmethod
    def _as_aware(value):
        """Разбирает ISO 8601 и приводит дату к текущему часовому поясу.

        Значение без смещения (например, из <input type="datetime-local">)
        трактуется как локальное время отеля, а не как UTC.
        """
        parsed = parse_datetime(value)
        if parsed is None:
            raise ValueError(
                'Некорректный формат даты: ожидается ISO 8601.'
            )
        if timezone.is_naive(parsed):
            parsed = timezone.make_aware(parsed, timezone.get_current_timezone())
        return parsed

    @action(detail=False, methods=['get'], url_path='check-availability')
    def check_availability(self, request):
        """GET /api/bookings/check-availability/?check_in=...&check_out=...&room_id=...

        Предварительная проверка (уровень 1). Окончательная гарантия —
        ограничение в СУБД (уровень 2), поэтому результат этой проверки
        не является обязательством: между проверкой и вставкой возможна гонка.
        """
        check_in_raw = request.query_params.get('check_in')
        check_out_raw = request.query_params.get('check_out')
        room_id = request.query_params.get('room_id')

        if not all([check_in_raw, check_out_raw, room_id]):
            return Response(
                {'error': 'Необходимо указать параметры: check_in, check_out, room_id'},
                status=status.HTTP_400_BAD_REQUEST,
            )

        try:
            check_in = self._as_aware(check_in_raw)
            check_out = self._as_aware(check_out_raw)
        except ValueError as exc:
            return Response({'error': str(exc)}, status=status.HTTP_400_BAD_REQUEST)

        if check_out <= check_in:
            return Response(
                {'error': 'Дата выезда должна быть позже даты заезда.'},
                status=status.HTTP_400_BAD_REQUEST,
            )

        # Пересечение интервалов: начало_существующей < конец_новой
        # И конец_существующей > начало_новой.
        overlapping = Booking.objects.filter(
            Q(status__in=ACTIVE_BOOKING_STATUSES),
            Q(booking_rooms__room_id=room_id),
            Q(check_in__lt=check_out) & Q(check_out__gt=check_in),
        ).exists()

        if overlapping:
            return Response(
                {'available': False, 'message': 'Выбранный номер уже забронирован на эти даты.'},
                status=status.HTTP_200_OK,
            )

        return Response(
            {'available': True, 'message': 'Номер свободен.'},
            status=status.HTTP_200_OK,
        )

    @action(detail=False, methods=['post'], url_path='quote')
    def quote(self, request):
        """POST /api/bookings/quote/ — предварительный расчёт стоимости.

        Клиент присылает номер, даты и услуги; сервер возвращает разбивку:
        стоимость проживания, услуги, процент и сумму скидки, итог.
        Цены берутся из базы, поэтому подменить их из интерфейса нельзя.
        """
        serializer = QuoteSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        data = serializer.validated_data

        services = [
            (item['service'], item.get('quantity', 1))
            for item in (data.get('services') or [])
        ]

        client = data.get('client')
        if client is None and not request.user.is_staff:
            client = getattr(request.user, 'client_profile', None)

        breakdown = build_breakdown(
            data['check_in'], data['check_out'], [data['room']], services, client
        )
        breakdown.pop('rooms', None)
        breakdown.pop('services', None)
        return Response(breakdown)

    def _change_status(self, request, new_status):
        """Переводит бронь в новый статус через процедуру БД.

        Правило переходов живёт в функции fn_transition_allowed, поэтому
        обойти его через API, админку или прямой вызов процедуры нельзя.
        """
        booking = self.get_object()
        try:
            with transaction.atomic():
                with connection.cursor() as cursor:
                    cursor.execute(
                        'call sp_change_booking_status(%s, %s, %s)',
                        [booking.id, new_status, request.user.is_staff],
                    )
        except DatabaseError as exc:
            message = str(exc).strip().splitlines()[0]
            return Response(
                {'error': message},
                status=status.HTTP_409_CONFLICT,
            )

        booking.refresh_from_db()
        return Response(
            BookingSerializer(booking, context=self.get_serializer_context()).data
        )

    @action(detail=True, methods=['post'], url_path='confirm')
    def confirm(self, request, pk=None):
        """Подтверждение брони. Доступно только сотруднику."""
        if not request.user.is_staff:
            return Response(
                {'error': 'Подтверждать бронь может только сотрудник.'},
                status=status.HTTP_403_FORBIDDEN,
            )
        return self._change_status(request, 'confirmed')

    @action(detail=True, methods=['post'], url_path='cancel')
    def cancel(self, request, pk=None):
        """Отмена. Сотрудник — в любом статусе, клиент — только «ожидает»."""
        booking = self.get_object()
        if not request.user.is_staff and booking.status != 'pending':
            return Response(
                {'error': 'Клиент может отменить только бронь в статусе «ожидает».'},
                status=status.HTTP_409_CONFLICT,
            )
        return self._change_status(request, 'cancelled')

    @action(detail=True, methods=['post'], url_path='complete')
    def complete(self, request, pk=None):
        """Завершение проживания. Доступно только сотруднику."""
        if not request.user.is_staff:
            return Response(
                {'error': 'Завершать бронь может только сотрудник.'},
                status=status.HTTP_403_FORBIDDEN,
            )
        return self._change_status(request, 'completed')

    def create(self, request, *args, **kwargs):
        """Создание брони с преобразованием нарушения целостности в 409 Conflict."""
        serializer = self.get_serializer(data=request.data)
        serializer.is_valid(raise_exception=True)

        try:
            # atomic() обязателен: после IntegrityError соединение нельзя
            # использовать до отката транзакции.
            with transaction.atomic():
                self.perform_create(serializer)
        except IntegrityError as exc:
            return Response(
                {
                    'error': 'Номер уже забронирован на выбранные даты '
                             '(конфликт зафиксирован на уровне СУБД).',
                    'detail': str(exc).strip().splitlines()[0],
                },
                status=status.HTTP_409_CONFLICT,
            )

        headers = self.get_success_headers(serializer.data)
        data = BookingSerializer(
            serializer.instance, context=self.get_serializer_context()
        ).data
        return Response(data, status=status.HTTP_201_CREATED, headers=headers)


class ClientViewSet(viewsets.ReadOnlyModelViewSet):
    """Справочник клиентов для выпадающего списка.

    Сотрудник видит всех клиентов, клиент — только собственную запись.
    Пагинация отключена: справочник должен отдаваться целиком, иначе
    при числе записей больше PAGE_SIZE часть клиентов недоступна в форме.
    """

    serializer_class = ClientSimpleSerializer
    permission_classes = [permissions.IsAuthenticated]
    pagination_class = None

    def get_queryset(self):
        queryset = Client.objects.select_related('user').all()
        user = self.request.user
        if user.is_staff:
            return queryset
        return queryset.filter(user=user)


class RoomViewSet(viewsets.ReadOnlyModelViewSet):
    """Справочник номеров. Пагинация отключена по той же причине."""

    queryset = Room.objects.select_related('room_type').all()
    serializer_class = RoomSimpleSerializer
    permission_classes = [permissions.IsAuthenticated]
    pagination_class = None


class ServiceViewSet(viewsets.ReadOnlyModelViewSet):
    """Справочник активных услуг для формы бронирования."""

    queryset = Service.objects.filter(is_active=True).order_by('name')
    serializer_class = ServiceSerializer
    permission_classes = [permissions.IsAuthenticated]
    pagination_class = None


class CurrentUserView(APIView):
    """Возвращает информацию о текущем авторизованном пользователе."""

    permission_classes = [permissions.IsAuthenticated]

    def get(self, request):
        user = request.user

        client_profile = Client.objects.filter(user=user).first()
        staff_profile = Staff.objects.filter(user=user).first()

        if user.is_staff:
            role = 'admin' if user.is_superuser else 'staff'
        else:
            role = 'client'

        return Response({
            'id': str(user.id),
            'username': user.username,
            'email': user.email,
            'first_name': user.first_name,
            'last_name': user.last_name,
            'date_joined': user.date_joined,
            'is_staff': user.is_staff,
            'is_superuser': user.is_superuser,
            'role': role,
            'client_profile': {
                'id': str(client_profile.id),
                'phone': client_profile.phone,
                'loyalty_points': client_profile.loyalty_points,
            } if client_profile else None,
            'staff_profile': {
                'id': str(staff_profile.id),
                'position': staff_profile.position,
                'hire_date': staff_profile.hire_date,
            } if staff_profile else None,
        })
