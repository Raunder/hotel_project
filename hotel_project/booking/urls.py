from django.urls import path, include
from rest_framework.routers import DefaultRouter
from .views import (
    BookingViewSet, ClientViewSet, RoomViewSet, ServiceViewSet, CurrentUserView
)


# Инициализируем роутер
router = DefaultRouter()

# Регистрируем ViewSet. 
# basename='booking' критически важен: он используется для генерации 
# имен URL-паттернов (например, 'booking-list', 'booking-check-availability')
router.register(r'bookings', BookingViewSet, basename='booking')
router.register(r'clients', ClientViewSet, basename='client')
router.register(r'rooms', RoomViewSet, basename='room')
router.register(r'services', ServiceViewSet, basename='service')

urlpatterns = [
    # Все маршруты, сгенерированные роутером, будут доступны по префиксу ''
    # (а полный путь сформируется в главном urls.py проекта)
    path('', include(router.urls)),
    path('me/', CurrentUserView.as_view(), name='current-user'),
]