from django.db import transaction
from rest_framework import serializers

from .models import (
    Booking, BookingRoom, BookingService, 
    Room, Service, Client, RoomType
)


# 1. Сериализатор для вложенного отображения номера
class RoomSerializer(serializers.ModelSerializer):
    room_type_name = serializers.CharField(source='room_type.name', read_only=True)
    
    class Meta:
        model = Room
        fields = ['id', 'room_number', 'floor', 'status', 'room_type_name']


# 2. Сериализатор для вложенного отображения услуги
class ServiceSerializer(serializers.ModelSerializer):
    class Meta:
        model = Service
        fields = ['id', 'name', 'price', 'is_active']


# 3. Сериализатор для чтения BookingRoom (показывает детали номера)
class BookingRoomReadSerializer(serializers.ModelSerializer):
    room = RoomSerializer(read_only=True)
    
    class Meta:
        model = BookingRoom
        fields = ['id', 'room', 'price_at_booking']


# 4. Сериализатор для чтения BookingService (показывает детали услуги)
class BookingServiceReadSerializer(serializers.ModelSerializer):
    service = ServiceSerializer(read_only=True)
    
    class Meta:
        model = BookingService
        fields = ['id', 'service', 'quantity']


# 7. Сериализатор для записи BookingRoom (используется при создании)
class BookingRoomWriteSerializer(serializers.ModelSerializer):
    class Meta:
        model = BookingRoom
        fields = ['room', 'price_at_booking']


#8. Сериализатор для записи BookingService (используется при создании)
class BookingServiceWriteSerializer(serializers.ModelSerializer):
    class Meta:
        model = BookingService
        fields = ['service', 'quantity']


# 5. Базовый сериализатор для ЧТЕНИЯ бронирования (GET-запросы)
class BookingSerializer(serializers.ModelSerializer):
    # Вложенные сериализаторы для отображения связанных данных
    booking_rooms = BookingRoomReadSerializer(many=True, read_only=True)
    booking_services = BookingServiceReadSerializer(many=True, read_only=True)
    
    # Добавляем читаемые поля из связанных моделей
    client_name = serializers.CharField(source='client.user.username', read_only=True)
    staff_name = serializers.CharField(source='staff.user.username', read_only=True, allow_null=True)
    
    class Meta:
        model = Booking
        fields = [
            'id', 'client', 'client_name', 'staff', 'staff_name',
            'check_in', 'check_out', 'total_amount', 'status', 
            'created_at', 'booking_rooms', 'booking_services'
        ]
        read_only_fields = ['id', 'created_at']


# 6. Сериализатор для СОЗДАНИЯ бронирования (POST-запрос)
class BookingCreateSerializer(serializers.ModelSerializer):
    # Позволяет передать список номеров при создании брони
    # Формат: [{"room": "uuid-номера", "price_at_booking": 5000.00}, ...]
    rooms = BookingRoomWriteSerializer(many=True, write_only=True)
    services = BookingServiceWriteSerializer(many=True, write_only=True, required=False)
    
    class Meta:
        model = Booking
        fields = [
            'id', 'client', 'check_in', 'check_out', 
            'status', 'total_amount', 'rooms', 'services'
        ]
        read_only_fields = ['id']
        # Клиента подставляет ViewSet из профиля текущего пользователя,
        # если бронь создаёт не сотрудник.
        extra_kwargs = {'client': {'required': False}}

    def validate(self, data):
        """
        Дополнительная валидация на уровне сериализатора.
        Проверяем, что даты имеют смысл.
        """
        check_in = data.get('check_in')
        check_out = data.get('check_out')

        if check_in and check_out and check_out <= check_in:
            raise serializers.ValidationError(
                "Дата выезда должна быть позже даты заезда."
            )

        rooms = data.get('rooms') or []
        if not rooms:
            raise serializers.ValidationError(
                {'rooms': 'Необходимо указать хотя бы один номер.'}
            )

        room_ids = [item['room'].id for item in rooms]
        if len(room_ids) != len(set(room_ids)):
            raise serializers.ValidationError(
                {'rooms': 'Один и тот же номер указан более одного раза.'}
            )

        # Клиент может бронировать только от своего имени.
        request = self.context.get('request')
        user = getattr(request, 'user', None)
        if user is not None and not user.is_staff and data.get('client') is None:
            profile = getattr(user, 'client_profile', None)
            if profile is None:
                raise serializers.ValidationError(
                    {'client': 'У пользователя нет профиля клиента.'}
                )
            data['client'] = profile

        if data.get('client') is None:
            raise serializers.ValidationError(
                {'client': 'Необходимо указать клиента.'}
            )

        return data

    @transaction.atomic
    def create(self, validated_data):
        """
        Переопределяем метод создания для обработки вложенных данных.
        """
        rooms_data = validated_data.pop('rooms', [])
        services_data = validated_data.pop('services', [])
        
        # Создаем основное бронирование
        booking = Booking.objects.create(**validated_data)
        
        # Создаем связи с номерами
        for room_data in rooms_data:
            BookingRoom.objects.create(booking=booking, **room_data)
        
        # Создаем связи с услугами
        for service_data in services_data:
            BookingService.objects.create(booking=booking, **service_data)
        
        return booking
    

# 9. Простой сериализатор для списка клиентов (выпадающий список)
class ClientSimpleSerializer(serializers.ModelSerializer):
    user_name = serializers.CharField(source='user.username', read_only=True)
    
    class Meta:
        model = Client
        fields = ['id', 'user_name', 'phone']


# 10. Простой сериализатор для списка номеров (выпадающий список)
class RoomSimpleSerializer(serializers.ModelSerializer):
    room_type_name = serializers.CharField(source='room_type.name', read_only=True)
    
    class Meta:
        model = Room
        fields = ['id', 'room_number', 'floor', 'status', 'room_type_name']