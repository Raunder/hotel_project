from rest_framework import permissions


class IsStaff(permissions.BasePermission):
    """Доступ только сотрудникам отеля (is_staff)."""

    message = 'Действие доступно только сотрудникам отеля.'

    def has_permission(self, request, view):
        user = request.user
        return bool(user and user.is_authenticated and user.is_staff)


class IsStaffOrOwner(permissions.BasePermission):
    """Сотрудник работает со всеми бронями, клиент — только со своими.

    Разграничение выполняется на уровне объекта, а не только выборки:
    проверка прав объекта обязательна, иначе прямой запрос по UUID
    (/api/bookings/<uuid>/) обходил бы фильтрацию queryset.
    """

    message = 'Нет доступа к чужому бронированию.'

    def has_permission(self, request, view):
        return bool(request.user and request.user.is_authenticated)

    def has_object_permission(self, request, view, obj):
        if request.user.is_staff:
            return True
        return obj.client.user_id == request.user.id
