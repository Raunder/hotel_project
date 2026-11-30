from django.contrib import admin
from django.contrib.auth.admin import UserAdmin as BaseUserAdmin
from .models import (
    User, Client, Staff, RoomType, Room, 
    Service, Booking, BookingRoom, BookingService
)


# 1. Кастомная модель пользователя
@admin.register(User)
class UserAdmin(BaseUserAdmin):
    """Расширенная админка для кастомного пользователя"""
    list_display = ('username', 'email', 'first_name', 'last_name', 'is_staff', 'date_joined')
    list_filter = ('is_staff', 'is_superuser', 'is_active', 'date_joined')
    search_fields = ('username', 'email', 'first_name', 'last_name')
    ordering = ('-date_joined',)


# 2. Профиль клиента
@admin.register(Client)
class ClientAdmin(admin.ModelAdmin):
    list_display = ('user', 'phone', 'loyalty_points', 'get_user_email')
    list_filter = ('loyalty_points',)
    search_fields = ('user__username', 'user__email', 'phone')
    
    def get_user_email(self, obj):
        return obj.user.email
    get_user_email.short_description = 'Email'
    get_user_email.admin_order_field = 'user__email'


# 3. Профиль сотрудника
@admin.register(Staff)
class StaffAdmin(admin.ModelAdmin):
    list_display = ('user', 'position', 'hire_date', 'get_user_email')
    list_filter = ('position', 'hire_date')
    search_fields = ('user__username', 'user__email', 'position')
    date_hierarchy = 'hire_date'
    
    def get_user_email(self, obj):
        return obj.user.email
    get_user_email.short_description = 'Email'
    get_user_email.admin_order_field = 'user__email'


# 4. Типы номеров (с иерархией)
@admin.register(RoomType)
class RoomTypeAdmin(admin.ModelAdmin):
    list_display = ('name', 'parent_type', 'base_price', 'capacity')
    list_filter = ('parent_type', 'capacity')
    search_fields = ('name',)
    
    fieldsets = (
        ('Основная информация', {
            'fields': ('name', 'base_price', 'capacity')
        }),
        ('Иерархия', {
            'fields': ('parent_type',),
            'classes': ('collapse',)
        }),
    )


# 5. Номера (inline для отображения типа номера)
@admin.register(Room)
class RoomAdmin(admin.ModelAdmin):
    list_display = ('room_number', 'floor', 'room_type', 'status')
    list_filter = ('status', 'floor', 'room_type')
    search_fields = ('room_number',)
    list_editable = ('status',)  # Можно менять статус прямо в списке
    
    fieldsets = (
        ('Основная информация', {
            'fields': ('room_number', 'floor', 'status')
        }),
        ('Категория', {
            'fields': ('room_type',)
        }),
    )


# 6. Дополнительные услуги
@admin.register(Service)
class ServiceAdmin(admin.ModelAdmin):
    list_display = ('name', 'price', 'is_active')
    list_filter = ('is_active',)
    search_fields = ('name',)
    list_editable = ('is_active',)


# 7. Inline для номеров в бронировании
class BookingRoomInline(admin.TabularInline):
    model = BookingRoom
    extra = 1  # Количество пустых строк для добавления
    autocomplete_fields = ('room',)


# 8. Inline для услуг в бронировании
class BookingServiceInline(admin.TabularInline):
    model = BookingService
    extra = 1
    autocomplete_fields = ('service',)


# 9. Бронирования (самая сложная модель)
@admin.register(Booking)
class BookingAdmin(admin.ModelAdmin):
    list_display = ('id_short', 'client', 'check_in', 'check_out', 'status', 'total_amount', 'created_at')
    list_filter = ('status', 'check_in', 'check_out')
    search_fields = ('client__user__username', 'id')
    date_hierarchy = 'check_in'
    readonly_fields = ('id', 'created_at')
    
    inlines = [BookingRoomInline, BookingServiceInline]
    
    fieldsets = (
        ('Основная информация', {
            'fields': ('id', 'client', 'status', 'total_amount')
        }),
        ('Даты', {
            'fields': ('check_in', 'check_out')
        }),
        ('Сотрудник', {
            'fields': ('staff',),
            'classes': ('collapse',)
        }),
        ('Метаданные', {
            'fields': ('created_at',),
            'classes': ('collapse',)
        }),
    )
    
    def id_short(self, obj):
        return str(obj.id)[:8] + '...'
    id_short.short_description = 'ID'
    id_short.admin_order_field = 'id'
    
    def get_queryset(self, request):
        """Оптимизация запросов для избежания N+1 проблемы"""
        return super().get_queryset(request).select_related('client__user', 'staff__user')


# 10. Прямая регистрация промежуточных таблиц (опционально)
@admin.register(BookingRoom)
class BookingRoomAdmin(admin.ModelAdmin):
    list_display = ('booking', 'room', 'price_at_booking')
    autocomplete_fields = ('booking', 'room')


@admin.register(BookingService)
class BookingServiceAdmin(admin.ModelAdmin):
    list_display = ('booking', 'service', 'quantity')
    autocomplete_fields = ('booking', 'service')