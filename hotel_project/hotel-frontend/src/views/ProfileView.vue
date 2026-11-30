<template>
  <div class="profile-container">
    <div v-if="loading" class="loading-detail">
      <div class="spinner"></div>
      <p>Загрузка профиля...</p>
    </div>

    <div v-else-if="user" class="profile-card">
      <div class="profile-header">
        <div class="profile-avatar">👤</div>
        <div class="profile-name">{{ user.first_name }} {{ user.last_name }}</div>
        <div class="profile-username">@{{ user.username }}</div>
      </div>

      <div class="profile-body">
        <!-- Основная информация -->
        <div class="profile-section">
          <h3>📋 Основная информация</h3>
          <div class="profile-grid">
            <div class="profile-item">
              <span class="profile-label">Имя пользователя</span>
              <span class="profile-value">{{ user.username }}</span>
            </div>
            <div class="profile-item">
              <span class="profile-label">Email</span>
              <span class="profile-value">{{ user.email || 'Не указан' }}</span>
            </div>
            <div class="profile-item">
              <span class="profile-label">Имя</span>
              <span class="profile-value">{{ user.first_name || 'Не указано' }}</span>
            </div>
            <div class="profile-item">
              <span class="profile-label">Фамилия</span>
              <span class="profile-value">{{ user.last_name || 'Не указана' }}</span>
            </div>
            <div class="profile-item">
              <span class="profile-label">Дата регистрации</span>
              <span class="profile-value">{{ formatDate(user.date_joined) }}</span>
            </div>
            <div class="profile-item">
              <span class="profile-label">Роли</span>
              <div>
                <span v-if="user.is_superuser" class="role-badge role-admin">Администратор</span>
                <span v-if="user.is_staff" class="role-badge role-staff">Сотрудник</span>
                <span v-if="!user.is_staff && !user.is_superuser" class="role-badge role-client">Клиент</span>
              </div>
            </div>
          </div>
        </div>

        <!-- Профиль клиента -->
        <div v-if="user.client_profile" class="profile-section">
          <h3>🎫 Профиль клиента</h3>
          <div class="profile-grid">
            <div class="profile-item">
              <span class="profile-label">Телефон</span>
              <span class="profile-value">{{ user.client_profile.phone }}</span>
            </div>
            <div class="profile-item">
              <span class="profile-label">Баллы лояльности</span>
              <span class="profile-value">{{ user.client_profile.loyalty_points }}</span>
            </div>
          </div>
        </div>

        <!-- Профиль сотрудника -->
        <div v-if="user.staff_profile" class="profile-section">
          <h3>💼 Профиль сотрудника</h3>
          <div class="profile-grid">
            <div class="profile-item">
              <span class="profile-label">Должность</span>
              <span class="profile-value">{{ user.staff_profile.position }}</span>
            </div>
            <div class="profile-item">
              <span class="profile-label">Дата найма</span>
              <span class="profile-value">{{ formatDate(user.staff_profile.hire_date) }}</span>
            </div>
          </div>
        </div>

        <!-- Если нет профилей -->
        <div v-if="!user.client_profile && !user.staff_profile" class="profile-section">
          <div class="no-profile">
            Профиль клиента или сотрудника не настроен. Обратитесь к администратору.
          </div>
        </div>
      </div>
    </div>
  </div>
</template>

<script setup>
import { ref, onMounted } from 'vue';
import { userApi } from '@/api/bookings';

const user = ref(null);
const loading = ref(true);

function formatDate(iso) {
  if (!iso) return '—';
  return new Date(iso).toLocaleDateString('ru-RU', {
    day: '2-digit',
    month: '2-digit',
    year: 'numeric'
  });
}

onMounted(async () => {
  try {
    const { data } = await userApi.getCurrentUser();
    user.value = data;
  } catch (e) {
    console.error('Ошибка загрузки профиля:', e);
  } finally {
    loading.value = false;
  }
});
</script>

<style src="@/assets/styles/components/profile.css"></style>