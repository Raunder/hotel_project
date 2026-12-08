import uuid
from django.db import models
from django.contrib.auth.models import AbstractUser

# 1. Кастомная модель пользователя (объединяет вашу сущность users)
class User(AbstractUser):
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    
    class Meta:
        db_table = 'users'

# 2. Иерархия типов номеров (ссылка на саму себя)
class RoomType(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    name = models.CharField(max_length=100, verbose_name="Название типа")
    # Иерархия: родительский тип может быть NULL (базовый тип)
    parent_type = models.ForeignKey(
        'self', on_delete=models.SET_NULL, null=True, blank=True, 
        related_name='subtypes', verbose_name="Родительский тип"
    )
    base_price = models.DecimalField(max_digits=10, decimal_places=2, verbose_name="Базовая цена")
    capacity = models.PositiveIntegerField(verbose_name="Вместимость")

    class Meta:
        db_table = 'room_types'
        verbose_name = "Тип номера"

class Client(models.Model):
    """Профиль клиента (связан с User)"""
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    user = models.OneToOneField(
        'User', on_delete=models.CASCADE, 
        related_name='client_profile',
        verbose_name="Пользователь"
    )
    phone = models.CharField(max_length=20, verbose_name="Телефон")
    loyalty_points = models.PositiveIntegerField(default=0, verbose_name="Баллы лояльности")

    class Meta:
        db_table = 'clients'
        verbose_name = "Клиент"

    def __str__(self):
        return f"Клиент: {self.user.username}"


class Staff(models.Model):
    """Профиль сотрудника"""
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    user = models.OneToOneField(
        'User', on_delete=models.CASCADE,
        related_name='staff_profile',
        verbose_name="Пользователь"
    )
    position = models.CharField(max_length=100, verbose_name="Должность")
    hire_date = models.DateField(verbose_name="Дата найма")

    class Meta:
        db_table = 'staff'
        verbose_name = "Сотрудник"


class Room(models.Model):
    """Конкретный номер в отеле"""
    STATUS_CHOICES = [
        ('available', 'Свободен'),
        ('cleaning', 'Уборка'),
        ('maintenance', 'Техобслуживание'),
        ('occupied', 'Занят'),
    ]
    
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    room_type = models.ForeignKey(
        RoomType, on_delete=models.RESTRICT,
        related_name='rooms',
        verbose_name="Тип номера"
    )
    room_number = models.CharField(max_length=20, unique=True, verbose_name="Номер комнаты")
    floor = models.PositiveIntegerField(verbose_name="Этаж")
    status = models.CharField(
        max_length=20, choices=STATUS_CHOICES, 
        default='available',
        verbose_name="Статус"
    )

    class Meta:
        db_table = 'rooms'
        verbose_name = "Номер"
        ordering = ['floor', 'room_number']

    def __str__(self):
        return f"№ {self.room_number} ({self.room_type.name})"


class Service(models.Model):
    """Дополнительные услуги (завтрак, трансфер и т.д.)"""
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    name = models.CharField(max_length=100, verbose_name="Название услуги")
    price = models.DecimalField(max_digits=10, decimal_places=2, verbose_name="Цена")
    is_active = models.BooleanField(default=True, verbose_name="Активна")

    class Meta:
        db_table = 'services'
        verbose_name = "Услуга"

    def __str__(self):
        return f"{self.name} ({self.price} руб.)"

class Booking(models.Model):
    STATUS_CHOICES = [
        ('draft', 'Черновик'),
        ('pending', 'Ожидает'),
        ('confirmed', 'Подтверждено'),
        ('cancelled', 'Отменено'),
        ('completed', 'Завершено'),
    ]
    
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    client = models.ForeignKey('Client', on_delete=models.RESTRICT, related_name='bookings', verbose_name="Клиент")
    
    # 👇 ДОБАВЛЯЕМ ЭТО ПОЛЕ 👇
    staff = models.ForeignKey(
        'Staff', on_delete=models.SET_NULL, null=True, blank=True,
        related_name='bookings', verbose_name="Сотрудник"
    )
    
    check_in = models.DateTimeField(verbose_name="Дата заезда")
    check_out = models.DateTimeField(verbose_name="Дата выезда")
    total_amount = models.DecimalField(max_digits=12, decimal_places=2, default=0, verbose_name="Итоговая сумма")
    discount_percent = models.DecimalField(
        max_digits=5, decimal_places=2, default=0, verbose_name="Скидка, %"
    )
    discount_amount = models.DecimalField(
        max_digits=12, decimal_places=2, default=0, verbose_name="Сумма скидки"
    )
    status = models.CharField(max_length=20, choices=STATUS_CHOICES, default='draft', verbose_name="Статус")
    created_at = models.DateTimeField(auto_now_add=True, verbose_name="Дата создания")

    class Meta:
        db_table = 'bookings'
        constraints = [
            models.CheckConstraint(
                condition=models.Q(check_out__gt=models.F('check_in')),
                name='valid_booking_dates'
            )
        ]
        verbose_name = "Бронирование"
        verbose_name_plural = "Бронирования"

    def __str__(self):
        return f"Бронь {self.id} ({self.status})"

class BookingService(models.Model):
    """Промежуточная таблица M:N: Бронь ↔ Услуги"""
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    booking = models.ForeignKey(
        Booking, on_delete=models.CASCADE,
        related_name='booking_services',
        verbose_name="Бронирование"
    )
    service = models.ForeignKey(
        Service, on_delete=models.RESTRICT,
        verbose_name="Услуга"
    )
    quantity = models.PositiveIntegerField(default=1, verbose_name="Количество")

    class Meta:
        db_table = 'booking_services'
        unique_together = ('booking', 'service')
        verbose_name = "Услуга в бронировании"



# 4. Промежуточная таблица M:N (Бронь -> Номера)
class BookingRoom(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    booking = models.ForeignKey(Booking, on_delete=models.CASCADE, related_name='booking_rooms')
    room = models.ForeignKey('Room', on_delete=models.RESTRICT)
    price_at_booking = models.DecimalField(
        max_digits=10, decimal_places=2,
        verbose_name="Цена за ночь на момент бронирования"
    )

    class Meta:
        db_table = 'booking_rooms'
        unique_together = ('booking', 'room') # Уникальность пары


class Amenity(models.Model):
    """Удобство номера: Wi-Fi, кондиционер, сейф и т. п."""
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    name = models.CharField(max_length=100, unique=True, verbose_name="Название")
    category = models.CharField(max_length=50, blank=True, verbose_name="Категория")
    is_active = models.BooleanField(default=True, verbose_name="Активно")

    class Meta:
        db_table = 'amenities'
        verbose_name = "Удобство"
        verbose_name_plural = "Удобства"
        ordering = ['name']

    def __str__(self):
        return self.name


class RoomAmenity(models.Model):
    """Связь M:N: номер ↔ удобство.

    Реализована явной моделью, как и остальные связи «многие ко многим»
    проекта: это позволяет добавлять атрибуты связи, не меняя схему.
    """
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    room = models.ForeignKey(
        Room, on_delete=models.CASCADE,
        related_name='amenities', verbose_name="Номер"
    )
    amenity = models.ForeignKey(
        Amenity, on_delete=models.CASCADE,
        related_name='rooms', verbose_name="Удобство"
    )

    class Meta:
        db_table = 'room_amenities'
        unique_together = ('room', 'amenity')
        verbose_name = "Удобство номера"
        verbose_name_plural = "Удобства номеров"

    def __str__(self):
        return f"{self.room} — {self.amenity}"


class AuditLog(models.Model):
    """Журнал изменений.

    Заполняется триггером audit_row (db/migrations/002_audit.sql) на таблицах
    bookings и rooms, поэтому через ORM сюда обычно только читают. Запись
    из приложения не запрещена, но не является штатным путём.
    """
    OPERATION_CHOICES = [
        ('INSERT', 'Создание'),
        ('UPDATE', 'Изменение'),
        ('DELETE', 'Удаление'),
    ]

    id = models.BigAutoField(primary_key=True)
    table_name = models.CharField(max_length=63, verbose_name="Таблица")
    record_id = models.CharField(max_length=64, verbose_name="Идентификатор записи")
    operation = models.CharField(
        max_length=10, choices=OPERATION_CHOICES, verbose_name="Операция"
    )
    old_data = models.JSONField(null=True, blank=True, verbose_name="Было")
    new_data = models.JSONField(null=True, blank=True, verbose_name="Стало")
    changed_by = models.CharField(max_length=100, verbose_name="Кто изменил")
    transaction_id = models.BigIntegerField(
        null=True, blank=True, verbose_name="Номер транзакции"
    )
    changed_at = models.DateTimeField(auto_now_add=True, verbose_name="Когда")

    class Meta:
        db_table = 'audit_log'
        verbose_name = "Запись журнала аудита"
        verbose_name_plural = "Журнал аудита"
        ordering = ['-changed_at']
        indexes = [
            models.Index(fields=['table_name', 'record_id'], name='audit_log_record_idx'),
            models.Index(fields=['changed_at'], name='audit_log_changed_idx'),
        ]

    def __str__(self):
        return (
            f"{self.changed_at:%d.%m.%Y %H:%M} {self.operation} "
            f"{self.table_name}#{self.record_id[:8]}"
        )

