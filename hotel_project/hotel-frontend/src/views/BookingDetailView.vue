<template>
  <div class="booking-detail-container">
    <div class="detail-header">
      <button @click="goBack" class="back-btn">
        Назад к списку
      </button>
    </div>

    <div v-if="loading" class="loading-detail">
      <div class="spinner"></div>
      <p>Загрузка данных бронирования...</p>
    </div>

    <div v-else-if="error" class="error-state">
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

      <!-- Управление статусом -->
      <div v-if="hasActions" class="detail-toolbar">
        <button
          v-if="canConfirm"
          class="btn-action confirm"
          :disabled="acting"
          @click="act('confirm')"
        >
          Подтвердить
        </button>
        <button
          v-if="canComplete"
          class="btn-action complete"
          :disabled="acting"
          @click="act('complete')"
        >
          Завершить
        </button>
        <button
          v-if="canCancel"
          class="btn-action cancel"
          :disabled="acting"
          @click="act('cancel')"
        >
          Отменить
        </button>
        <span v-if="actionMessage" class="action-message">{{ actionMessage }}</span>
      </div>

      <div v-if="actionError" class="action-error">{{ actionError }}</div>

      <div class="detail-card-body">
        <!-- Основная информация -->
        <div class="detail-section">
          <h3>Основная информация</h3>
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
              <span class="detail-label">Скидка</span>
              <span class="detail-value">
                {{ Number(booking.discount_percent) }} %
                ({{ formatPrice(booking.discount_amount) }})
              </span>
            </div>
            <div class="detail-item">
              <span class="detail-label">Итоговая сумма</span>
              <span class="detail-value large">{{ formatPrice(booking.total_amount) }}</span>
            </div>
          </div>
        </div>

        <!-- Даты -->
        <div class="detail-section">
          <h3>Даты проживания</h3>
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
          <h3>Номера</h3>
          <div v-if="booking.booking_rooms && booking.booking_rooms.length" class="rooms-list">
            <div v-for="roomItem in booking.booking_rooms" :key="roomItem.id" class="room-item">
              <div class="room-info">
                <span class="room-number">№ {{ roomItem.room.room_number }}</span>
                <span class="room-type">{{ roomItem.room.room_type_name }} (Этаж {{ roomItem.room.floor }})</span>
              </div>
              <span class="room-price">{{ formatPrice(roomItem.price_at_booking) }} / ночь</span>
            </div>
          </div>
          <div v-else class="no-profile">
            Номера не указаны
          </div>
        </div>

        <!-- Услуги -->
        <div v-if="booking.booking_services && booking.booking_services.length" class="detail-section">
          <h3>Дополнительные услуги</h3>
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
import { computed, onMounted, ref } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { bookingsApi, userApi } from '@/api/bookings';

const route = useRoute();
const router = useRouter();

const booking = ref(null);
const currentUser = ref(null);
const loading = ref(true);
const error = ref('');
const acting = ref(false);
const actionMessage = ref('');
const actionError = ref('');

const isStaff = computed(() => currentUser.value?.role === 'staff');

const canConfirm = computed(
  () => isStaff.value && ['draft', 'pending'].includes(booking.value?.status)
);
const canComplete = computed(
  () => isStaff.value && booking.value?.status === 'confirmed'
);
const canCancel = computed(() => {
  if (!booking.value || booking.value.status === 'cancelled') return false;
  // Сотрудник отменяет в любом состоянии, клиент — только «ожидает».
  return isStaff.value || booking.value.status === 'pending';
});
const hasActions = computed(
  () => canConfirm.value || canComplete.value || canCancel.value
);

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
  }).format(Number(amount) || 0);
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
  return Math.ceil(diffTime / (1000 * 60 * 60 * 24));
}

async function loadBooking() {
  const { data } = await bookingsApi.getById(route.params.id);
  booking.value = data;
}

async function act(kind) {
  const labels = { confirm: 'подтвердить', complete: 'завершить', cancel: 'отменить' };
  if (!window.confirm(`Действительно ${labels[kind]} бронирование?`)) return;

  acting.value = true;
  actionMessage.value = '';
  actionError.value = '';
  try {
    await bookingsApi[kind](booking.value.id);
    await loadBooking();
    actionMessage.value = `Статус изменён: ${getStatusText(booking.value.status)}`;
  } catch (e) {
    const data = e.response?.data;
    actionError.value =
      data?.error ||
      data?.detail ||
      'Не удалось изменить статус бронирования.';
  } finally {
    acting.value = false;
  }
}

onMounted(async () => {
  try {
    const [bookingResponse, meResponse] = await Promise.all([
      bookingsApi.getById(route.params.id),
      userApi.getCurrentUser(),
    ]);
    booking.value = bookingResponse.data;
    currentUser.value = meResponse.data;
  } catch (e) {
    error.value = 'Не удалось загрузить данные бронирования';
    console.error(e);
  } finally {
    loading.value = false;
  }
});
</script>

<style src="@/assets/styles/components/booking-detail.css"></style>

<style scoped>
.detail-toolbar {
  display: flex;
  align-items: center;
  gap: 12px;
  padding: 16px 24px;
  background: var(--color-surface);
  border-bottom: 1px solid var(--color-border);
  flex-wrap: wrap;
}

.btn-action {
  border: none;
  border-radius: var(--radius-sm);
  padding: 10px 18px;
  font-weight: 600;
  cursor: pointer;
  transition: border-color var(--transition-fast), background-color var(--transition-fast);
}

.btn-action:disabled {
  opacity: 0.6;
  cursor: not-allowed;
}

.btn-action.confirm {
  background: var(--color-success);
  color: var(--color-white);
}

.btn-action.complete {
  background: var(--color-primary);
  color: var(--color-white);
}

.btn-action.cancel {
  background: var(--color-danger);
  color: var(--color-white);
}

.action-message {
  color: var(--color-success);
  font-weight: 600;
}

.action-error {
  margin: 16px 24px 0;
  padding: 10px 14px;
  border-radius: var(--radius-sm);
  background: var(--color-danger-bg);
  color: var(--color-danger);
  border: 1px solid var(--color-danger-border);
}
</style>
