<template>
  <div class="booking-container">
    <div class="form-card">
      <h2>📝 Новое бронирование</h2>
      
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

        <!-- Выпадающие списки вместо UUID -->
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
          </div>
        </div>

        <!-- Кнопка проверки -->
        <div class="action-group">
          <button 
            type="button" 
            class="btn-check" 
            @click="checkAvailability" 
            :disabled="checking || !checkIn || !checkOut || !roomId"
          >
            {{ checking ? 'Проверка...' : '🔍 Проверить доступность' }}
          </button>
        </div>

        <!-- Обратная связь о доступности -->
        <div v-if="availability !== null" :class="['feedback-box', availability ? 'success' : 'error']">
          {{ availability ? '✅ Номер свободен на выбранные даты' : '❌ Номер уже занят на эти даты (овербукинг)' }}
        </div>

        <!-- Цена -->
        <div class="form-group">
          <label>Стоимость бронирования (₽)</label>
          <input v-model.number="price" type="number" step="0.01" min="0" required placeholder="Например: 5000" />
        </div>

        <!-- Кнопка отправки -->
        <button 
          type="submit" 
          class="btn-submit" 
          :disabled="availability === false || submitting"
        >
          {{ submitting ? 'Создание...' : '✨ Подтвердить и создать бронь' }}
        </button>

        <!-- Глобальная ошибка -->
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
const price = ref(0);

// Состояния загрузки и обратной связи
const clients = ref([]);
const rooms = ref([]);
const loadingData = ref(true);
const availability = ref(null);
const checking = ref(false);
const submitting = ref(false);
const submitError = ref('');
const currentUser = ref(null);

// Клиент бронирует только от своего имени — выбор клиента блокируется.
const clientLocked = computed(
  () => Boolean(currentUser.value) && currentUser.value.role !== 'staff'
);

onMounted(async () => {
  try {
    const [clientsData, roomsData, meResponse] = await Promise.all([
      referenceApi.getClients(),
      referenceApi.getRooms(),
      userApi.getCurrentUser(),
    ]);

    currentUser.value = meResponse.data;
    clients.value = clientsData;
    rooms.value = roomsData.filter((room) => room.status === 'available');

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

// Результат прошлой проверки относится к старым параметрам — сбрасываем его,
// иначе плашка «номер свободен» вводит в заблуждение после смены дат.
watch([checkIn, checkOut, roomId], () => {
  availability.value = null;
});

function getStatusText(status) {
  const map = { 'available': 'Свободен', 'cleaning': 'Уборка', 'maintenance': 'Ремонт', 'occupied': 'Занят' };
  return map[status] || status;
}

// <input type="datetime-local"> отдаёт локальное время без смещения.
// На сервер оно уходит в UTC, чтобы не смешиваться с часовым поясом отеля.
function toIso(value) {
  return new Date(value).toISOString();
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
    await bookingsApi.create({
      client: clientId.value || undefined,
      check_in: toIso(checkIn.value),
      check_out: toIso(checkOut.value),
      status: 'pending',
      total_amount: price.value,
      rooms: [{ room: roomId.value, price_at_booking: price.value }],
    });
    router.push({ name: 'bookings' });
  } catch (e) {
    const data = e.response?.data;
    // 409 приходит от уровня СУБД: номер заняли между проверкой и сохранением.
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
  background: #ffffff;
  border-radius: 12px;
  box-shadow: 0 4px 20px rgba(0, 0, 0, 0.08);
  padding: 32px;
}

h2 {
  margin-top: 0;
  color: #2c3e50;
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
  color: #34495e;
  font-size: 0.9rem;
}

.hint {
  color: var(--color-text-secondary);
  font-size: 0.85rem;
}

input, select {
  padding: 10px 14px;
  border: 1px solid #dcdfe6;
  border-radius: 6px;
  font-size: 1rem;
  transition: border-color 0.2s, box-shadow 0.2s;
}

input:focus, select:focus {
  outline: none;
  border-color: #409eff;
  box-shadow: 0 0 0 3px rgba(64, 158, 255, 0.1);
}

input:disabled, select:disabled {
  background-color: #f5f7fa;
  cursor: not-allowed;
}

.action-group {
  display: flex;
  justify-content: center;
  margin: 10px 0;
}

.btn-check {
  background-color: #f0f2f5;
  color: #606266;
  border: 1px solid #dcdfe6;
  padding: 10px 24px;
  border-radius: 6px;
  cursor: pointer;
  font-weight: 600;
  transition: all 0.2s;
}

.btn-check:hover:not(:disabled) {
  background-color: #e6e8eb;
  border-color: #c0c4cc;
}

.feedback-box {
  padding: 12px 16px;
  border-radius: 6px;
  font-weight: 500;
  text-align: center;
}

.feedback-box.success {
  background-color: #f0f9eb;
  color: #67c23a;
  border: 1px solid #e1f3d8;
}

.feedback-box.error {
  background-color: #fef0f0;
  color: #f56c6c;
  border: 1px solid #fde2e2;
}

.btn-submit {
  background-color: #409eff;
  color: white;
  border: none;
  padding: 14px;
  border-radius: 6px;
  font-size: 1.1rem;
  font-weight: 600;
  cursor: pointer;
  transition: background-color 0.2s;
  margin-top: 10px;
}

.btn-submit:hover:not(:disabled) {
  background-color: #66b1ff;
}

.btn-submit:disabled {
  background-color: #a0cfff;
  cursor: not-allowed;
}

@media (max-width: 600px) {
  .form-row {
    grid-template-columns: 1fr;
  }
}
</style>
