<template>
  <div class="booking-container">
    <div class="form-card">
      <h2>Новое бронирование</h2>

      <form @submit.prevent="submitBooking" class="booking-form">
        <!-- Даты -->
        <div class="form-row">
          <div class="form-group">
            <label>Дата и время заезда</label>
            <input v-model="checkIn" type="datetime-local" required />
          </div>
          <div class="form-group">
            <label>Дата и время выезда</label>
            <input v-model="checkOut" type="datetime-local" required />
          </div>
        </div>

        <!-- Клиент и номер -->
        <div class="form-row">
          <div class="form-group">
            <label>Клиент</label>
            <select v-model="clientId" required :disabled="loadingData || clientLocked">
              <option value="" disabled>Выберите клиента...</option>
              <option v-for="client in clients" :key="client.id" :value="client.id">
                {{ client.user_name }} ({{ client.phone }})
              </option>
            </select>
            <small v-if="clientLocked" class="hint">
              Бронирование оформляется на текущего пользователя.
            </small>
          </div>

          <div class="form-group">
            <label>Номер комнаты</label>
            <select v-model="roomId" required :disabled="loadingData">
              <option value="" disabled>Выберите номер...</option>
              <option v-for="room in rooms" :key="room.id" :value="room.id">
                № {{ room.room_number }} ({{ room.room_type_name }}) - {{ getStatusText(room.status) }}
              </option>
            </select>
            <small v-if="selectedRoom" class="hint">
              Тип: {{ selectedRoom.room_type_name }}
            </small>
          </div>
        </div>

        <!-- Дополнительные услуги -->
        <fieldset class="services">
          <legend>Дополнительные услуги</legend>
          <p v-if="!services.length" class="hint">Активных услуг нет.</p>
          <div v-for="service in services" :key="service.id" class="service-row">
            <label class="service-check">
              <input
                type="checkbox"
                :checked="isSelected(service.id)"
                @change="toggleService(service.id)"
              />
              <span>{{ service.name }}</span>
              <span class="service-price">{{ formatPrice(service.price) }}</span>
            </label>
            <input
              v-if="isSelected(service.id)"
              v-model.number="selected[service.id]"
              type="number"
              min="1"
              step="1"
              class="service-qty"
              @change="refreshQuote"
            />
          </div>
        </fieldset>

        <!-- Проверка доступности -->
        <div class="action-group">
          <button
            type="button"
            class="btn-check"
            @click="checkAvailability"
            :disabled="checking || !checkIn || !checkOut || !roomId"
          >
            {{ checking ? 'Проверка...' : 'Проверить доступность' }}
          </button>
        </div>

        <div v-if="availability !== null" :class="['feedback-box', availability ? 'success' : 'error']">
          {{ availability ? 'Номер свободен на выбранные даты' : 'Номер занят на выбранные даты' }}
        </div>

        <!-- Расчёт стоимости -->
        <div v-if="quote" class="quote-box">
          <h3>Расчёт стоимости</h3>
          <div class="quote-row">
            <span>{{ quote.nights }} ноч. × {{ formatPrice(quote.room_price_per_night) }}</span>
            <span>{{ formatPrice(quote.room_total) }}</span>
          </div>
          <div v-if="quote.services_total > 0" class="quote-row">
            <span>Услуги</span>
            <span>{{ formatPrice(quote.services_total) }}</span>
          </div>
          <div class="quote-row">
            <span>Стоимость до скидки</span>
            <span>{{ formatPrice(quote.gross_amount) }}</span>
          </div>
          <div v-if="quote.discount_amount > 0" class="quote-row discount">
            <span>Скидка {{ quote.discount_percent }} %</span>
            <span>−{{ formatPrice(quote.discount_amount) }}</span>
          </div>
          <div class="quote-row total">
            <span>Итого</span>
            <span>{{ formatPrice(quote.total_amount) }}</span>
          </div>
        </div>
        <p v-else class="hint">
          Стоимость рассчитывается автоматически: цена типа номера × количество ночей,
          услуги и скидка.
        </p>

        <button
          type="submit"
          class="btn-submit"
          :disabled="availability === false || submitting || !quote"
        >
          {{ submitting ? 'Создание...' : 'Создать бронь' }}
        </button>

        <div v-if="submitError" class="feedback-box error">
          {{ submitError }}
        </div>
      </form>
    </div>
  </div>
</template>

<script setup>
import { computed, onMounted, ref, watch } from 'vue';
import { useRouter } from 'vue-router';
import { bookingsApi, referenceApi, userApi } from '@/api/bookings';

const router = useRouter();

// Данные формы
const checkIn = ref('');
const checkOut = ref('');
const clientId = ref('');
const roomId = ref('');

// Выбранные услуги: { id: количество }
const selected = ref({});

// Состояния загрузки и обратной связи
const clients = ref([]);
const rooms = ref([]);
const services = ref([]);
const loadingData = ref(true);
const availability = ref(null);
const checking = ref(false);
const submitting = ref(false);
const submitError = ref('');
const currentUser = ref(null);
const quote = ref(null);

let quoteTimer = null;

const clientLocked = computed(
  () => Boolean(currentUser.value) && currentUser.value.role !== 'staff'
);

const selectedRoom = computed(
  () => rooms.value.find((room) => room.id === roomId.value) || null
);

const selectedServices = computed(() =>
  Object.entries(selected.value)
    .filter(([, qty]) => Number(qty) > 0)
    .map(([id, qty]) => ({ service: id, quantity: Number(qty) }))
);

onMounted(async () => {
  try {
    const [clientsData, roomsData, servicesData, meResponse] = await Promise.all([
      referenceApi.getClients(),
      referenceApi.getRooms(),
      referenceApi.getServices(),
      userApi.getCurrentUser(),
    ]);

    currentUser.value = meResponse.data;
    clients.value = clientsData;
    rooms.value = roomsData.filter((room) => room.status === 'available');
    services.value = servicesData;

    if (clientLocked.value) {
      clientId.value = meResponse.data.client_profile?.id ?? '';
    }
  } catch (e) {
    console.error('Ошибка загрузки данных:', e);
    submitError.value = 'Не удалось загрузить справочники. Обновите страницу.';
  } finally {
    loadingData.value = false;
  }
});

// Результат прошлой проверки относится к старым параметрам — сбрасываем его.
watch([checkIn, checkOut, roomId], () => {
  availability.value = null;
  refreshQuote();
});

function getStatusText(status) {
  const map = { 'available': 'Свободен', 'cleaning': 'Уборка', 'maintenance': 'Ремонт', 'occupied': 'Занят' };
  return map[status] || status;
}

function isSelected(id) {
  return Object.prototype.hasOwnProperty.call(selected.value, id);
}

function toggleService(id) {
  if (isSelected(id)) {
    const next = { ...selected.value };
    delete next[id];
    selected.value = next;
  } else {
    selected.value = { ...selected.value, [id]: 1 };
  }
  refreshQuote();
}

// <input type="datetime-local"> отдаёт локальное время без смещения;
// на сервер уходит UTC.
function toIso(value) {
  return new Date(value).toISOString();
}

function formatPrice(amount) {
  return new Intl.NumberFormat('ru-RU', {
    style: 'currency',
    currency: 'RUB',
    minimumFractionDigits: 0,
  }).format(Number(amount) || 0);
}

function refreshQuote() {
  clearTimeout(quoteTimer);
  if (!roomId.value || !checkIn.value || !checkOut.value) {
    quote.value = null;
    return;
  }
  quoteTimer = setTimeout(async () => {
    try {
      const { data } = await bookingsApi.quote({
        client: clientId.value || null,
        room: roomId.value,
        check_in: toIso(checkIn.value),
        check_out: toIso(checkOut.value),
        services: selectedServices.value,
      });
      quote.value = data;
    } catch (e) {
      quote.value = null;
      if (e.response?.status === 400) {
        submitError.value = 'Проверьте корректность дат бронирования.';
      }
    }
  }, 300);
}

async function checkAvailability() {
  if (!checkIn.value || !checkOut.value || !roomId.value) return;

  checking.value = true;
  availability.value = null;
  try {
    const { data } = await bookingsApi.checkAvailability(
      toIso(checkIn.value),
      toIso(checkOut.value),
      roomId.value
    );
    availability.value = data.available;
  } catch (e) {
    availability.value = false;
    if (e.response?.status === 400) {
      submitError.value = e.response.data?.error || 'Проверьте корректность дат.';
    }
  } finally {
    checking.value = false;
  }
}

async function submitBooking() {
  submitting.value = true;
  submitError.value = '';
  try {
    // Цену не передаём: сервер считает её сам по типу номера и услугам.
    await bookingsApi.create({
      client: clientId.value || undefined,
      check_in: toIso(checkIn.value),
      check_out: toIso(checkOut.value),
      status: 'pending',
      rooms: [{ room: roomId.value }],
      services: selectedServices.value,
    });
    router.push({ name: 'bookings' });
  } catch (e) {
    const data = e.response?.data;
    submitError.value =
      data?.error ||
      data?.detail ||
      Object.values(data || {}).flat().join(' ') ||
      'Не удалось создать бронирование. Попробуйте позже.';
  } finally {
    submitting.value = false;
  }
}
</script>

<style scoped>
.booking-container {
  max-width: 800px;
  margin: 40px auto;
  padding: 0 20px;
}

.form-card {
    border: 1px solid var(--color-border);
  background: var(--color-white);
  border-radius: var(--radius-lg);
  padding: 32px;
}

h2 {
  margin-top: 0;
  color: var(--color-text-primary);
  text-align: center;
  margin-bottom: 24px;
}

.booking-form {
  display: flex;
  flex-direction: column;
  gap: 20px;
}

.form-row {
  display: grid;
  grid-template-columns: 1fr 1fr;
  gap: 20px;
}

.form-group {
  display: flex;
  flex-direction: column;
  gap: 6px;
}

label {
  font-weight: 600;
  color: var(--color-text-primary);
  font-size: 0.9rem;
}

.hint {
  color: var(--color-text-secondary);
  font-size: 0.85rem;
}

input, select {
  padding: 10px 14px;
  border: 1px solid var(--color-border);
  border-radius: 6px;
  font-size: 1rem;
  transition: border-color var(--transition-fast);
}

input:focus, select:focus {
  outline: none;
  border-color: var(--color-primary);
}

input:disabled, select:disabled {
  background-color: var(--color-surface);
  cursor: not-allowed;
}

.services {
  border: 1px solid var(--color-border);
  border-radius: 8px;
  padding: 12px 16px 4px;
  margin: 0;
}

.services legend {
  padding: 0 6px;
  font-weight: 600;
  color: var(--color-text-primary);
  font-size: 0.9rem;
}

.service-row {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 12px;
  padding: 6px 0;
  border-bottom: 1px solid var(--color-border-light);
}

.service-row:last-child {
  border-bottom: none;
}

.service-check {
  display: flex;
  align-items: center;
  gap: 10px;
  font-weight: 400;
  color: var(--color-text-primary);
  cursor: pointer;
  flex: 1;
}

.service-price {
  color: var(--color-text-secondary);
  font-size: 0.9rem;
}

.service-qty {
  width: 72px;
  padding: 6px 8px;
}

.action-group {
  display: flex;
  justify-content: center;
  margin: 4px 0;
}

.btn-check {
  background-color: var(--color-border-light);
  color: var(--color-text-secondary);
  border: 1px solid var(--color-border);
  padding: 10px 24px;
  border-radius: 6px;
  cursor: pointer;
  font-weight: 600;
  transition: all 0.2s;
}

.btn-check:hover:not(:disabled) {
  background-color: var(--color-border);
  border-color: var(--color-border);
}

.feedback-box {
  padding: 12px 16px;
  border-radius: 6px;
  font-weight: 500;
  text-align: center;
}

.feedback-box.success {
  background-color: var(--color-success-bg);
  color: var(--color-success);
  border: 1px solid var(--color-success-border);
}

.feedback-box.error {
  background-color: var(--color-danger-bg);
  color: var(--color-danger);
  border: 1px solid var(--color-danger-border);
}

.quote-box {
  background: var(--color-surface);
  border: 1px solid var(--color-border);
  border-radius: 8px;
  padding: 16px 20px;
}

.quote-box h3 {
  margin: 0 0 12px;
  font-size: 1rem;
  color: var(--color-text-primary);
}

.quote-row {
  display: flex;
  justify-content: space-between;
  padding: 4px 0;
  color: var(--color-text-primary);
}

.quote-row.discount {
  color: var(--color-success);
}

.quote-row.total {
  margin-top: 8px;
  padding-top: 8px;
  border-top: 2px solid var(--color-border);
  font-weight: 700;
  font-size: 1.15rem;
}

.btn-submit {
  background-color: var(--color-primary);
  color: white;
  border: none;
  padding: 14px;
  border-radius: 6px;
  font-size: 1.1rem;
  font-weight: 600;
  cursor: pointer;
  transition: background-color 0.2s;
}

.btn-submit:hover:not(:disabled) {
  background-color: var(--color-primary-dark);
}

.btn-submit:disabled {
  background-color: var(--color-primary-muted);
  cursor: not-allowed;
}

@media (max-width: 600px) {
  .form-row {
    grid-template-columns: 1fr;
  }
}
</style>
