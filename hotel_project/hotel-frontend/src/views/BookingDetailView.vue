<template>
  <div class="booking-detail-container">
    <div class="detail-header">
      <button @click="goBack" class="back-btn">
        ← Назад к списку
      </button>
    </div>

    <div v-if="loading" class="loading-detail">
      <div class="spinner"></div>
      <p>Загрузка данных бронирования...</p>
    </div>

    <div v-else-if="error" class="error-state">
      <div class="error-icon">❌</div>
      <h3>Ошибка загрузки</h3>
      <p>{{ error }}</p>
      <button @click="goBack" class="btn-create-large">
        Вернуться к списку
      </button>
    </div>

    <div v-else-if="booking" class="detail-card">
      <div class="detail-card-header">
        <h2>Бронирование #{{ booking.id.slice(0, 8) }}</h2>
        <span :class="['status-badge', `status-${booking.status}`]">
          {{ getStatusText(booking.status) }}
        </span>
      </div>

      <div class="detail-card-body">
        <!-- Основная информация -->
        <div class="detail-section">
          <h3>📋 Основная информация</h3>
          <div class="detail-grid">
            <div class="detail-item">
              <span class="detail-label">Клиент</span>
              <span class="detail-value">{{ booking.client_name || 'Не указан' }}</span>
            </div>
            <div class="detail-item">
              <span class="detail-label">Сотрудник</span>
              <span class="detail-value">{{ booking.staff_name || 'Не назначен' }}</span>
            </div>
            <div class="detail-item">
              <span class="detail-label">Дата создания</span>
              <span class="detail-value">{{ formatDate(booking.created_at) }}</span>
            </div>
            <div class="detail-item">
              <span class="detail-label">Итоговая сумма</span>
              <span class="detail-value large">{{ formatPrice(booking.total_amount) }}</span>
            </div>
          </div>
        </div>

        <!-- Даты -->
        <div class="detail-section">
          <h3>📅 Даты проживания</h3>
          <div class="detail-grid">
            <div class="detail-item">
              <span class="detail-label">Заезд</span>
              <span class="detail-value">{{ formatDate(booking.check_in) }}</span>
            </div>
            <div class="detail-item">
              <span class="detail-label">Выезд</span>
              <span class="detail-value">{{ formatDate(booking.check_out) }}</span>
            </div>
            <div class="detail-item">
              <span class="detail-label">Количество ночей</span>
              <span class="detail-value">{{ calculateNights() }}</span>
            </div>
          </div>
        </div>

        <!-- Номера -->
        <div class="detail-section">
          <h3>🛏 Забронированные номера</h3>
          <div v-if="booking.booking_rooms && booking.booking_rooms.length" class="rooms-list">
            <div v-for="roomItem in booking.booking_rooms" :key="roomItem.id" class="room-item">
              <div class="room-info">
                <span class="room-number">№ {{ roomItem.room.room_number }}</span>
                <span class="room-type">{{ roomItem.room.room_type_name }} (Этаж {{ roomItem.room.floor }})</span>
              </div>
              <span class="room-price">{{ formatPrice(roomItem.price_at_booking) }}</span>
            </div>
          </div>
          <div v-else class="no-profile">
            Номера не указаны
          </div>
        </div>

        <!-- Услуги -->
        <div v-if="booking.booking_services && booking.booking_services.length" class="detail-section">
          <h3>🍽 Дополнительные услуги</h3>
          <div class="rooms-list">
            <div v-for="serviceItem in booking.booking_services" :key="serviceItem.id" class="room-item">
              <div class="room-info">
                <span class="room-number">{{ serviceItem.service.name }}</span>
                <span class="room-type">Количество: {{ serviceItem.quantity }}</span>
              </div>
              <span class="room-price">{{ formatPrice(serviceItem.service.price * serviceItem.quantity) }}</span>
            </div>
          </div>
        </div>
      </div>
    </div>
  </div>
</template>

<script setup>
import { ref, onMounted } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { bookingsApi } from '@/api/bookings';

const route = useRoute();
const router = useRouter();

const booking = ref(null);
const loading = ref(true);
const error = ref('');

function goBack() {
  router.push({ name: 'bookings' });
}

function formatDate(iso) {
  if (!iso) return '—';
  return new Date(iso).toLocaleDateString('ru-RU', {
    day: '2-digit',
    month: '2-digit',
    year: 'numeric',
    hour: '2-digit',
    minute: '2-digit'
  });
}

function formatPrice(amount) {
  return new Intl.NumberFormat('ru-RU', {
    style: 'currency',
    currency: 'RUB',
    minimumFractionDigits: 0
  }).format(amount);
}

function getStatusText(status) {
  const map = {
    'draft': 'Черновик',
    'pending': 'Ожидает',
    'confirmed': 'Подтверждено',
    'cancelled': 'Отменено',
    'completed': 'Завершено'
  };
  return map[status] || status;
}

function calculateNights() {
  if (!booking.value?.check_in || !booking.value?.check_out) return 0;
  const start = new Date(booking.value.check_in);
  const end = new Date(booking.value.check_out);
  const diffTime = Math.abs(end - start);
  const diffDays = Math.ceil(diffTime / (1000 * 60 * 60 * 24));
  return diffDays;
}

onMounted(async () => {
  try {
    const { data } = await bookingsApi.getById(route.params.id);
    booking.value = data;
  } catch (e) {
    error.value = 'Не удалось загрузить данные бронирования';
    console.error(e);
  } finally {
    loading.value = false;
  }
});
</script>

<style src="@/assets/styles/components/booking-detail.css"></style>