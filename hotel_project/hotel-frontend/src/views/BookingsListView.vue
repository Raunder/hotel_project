<template>
  <div class="bookings-container">
    <div class="page-header">
      <h2>📋 Список бронирований</h2>
      <router-link to="/bookings/create" class="btn-create">
        ➕ Создать новое бронирование
      </router-link>
    </div>

    <!-- Панель фильтров -->
    <div class="filters-panel">
      <div class="filter-group">
        <label>Статус:</label>
        <select v-model="filters.status" @change="applyFilters">
          <option value="">Все статусы</option>
          <option value="draft">Черновик</option>
          <option value="pending">Ожидает</option>
          <option value="confirmed">Подтверждено</option>
          <option value="cancelled">Отменено</option>
          <option value="completed">Завершено</option>
        </select>
      </div>

      <div class="filter-group">
        <label>Поиск по клиенту:</label>
        <input 
          v-model="filters.search" 
          @input="debouncedSearch" 
          type="text" 
          placeholder="Введите имя клиента..."
        />
      </div>

      <div class="filter-group">
        <label>Сортировка:</label>
        <select v-model="filters.ordering" @change="applyFilters">
          <option value="-created_at">Сначала новые</option>
          <option value="created_at">Сначала старые</option>
          <option value="-total_amount">По убыванию суммы</option>
          <option value="total_amount">По возрастанию суммы</option>
          <option value="-check_in">По дате заезда (новые)</option>
        </select>
      </div>
    </div>

    <div v-if="loading" class="loading">
      <div class="spinner"></div>
      <p>Загрузка данных...</p>
    </div>

    <div v-else-if="loadError" class="empty-state">
      <div class="empty-icon">⚠️</div>
      <h3>{{ loadError }}</h3>
      <button @click="loadBookings" class="btn-create-large">
        Повторить запрос
      </button>
    </div>

    <div v-else-if="bookings.length" class="bookings-grid">
      <router-link 
  v-for="booking in bookings" 
  :key="booking.id" 
  :to="{ name: 'booking-detail', params: { id: booking.id } }"
  class="booking-card-link"
>
  <div class="booking-card">
    <div class="card-header">
      <div class="booking-id">
        <span class="id-label">ID:</span>
        <span class="id-value">{{ booking.id.slice(0, 8) }}...</span>
      </div>
      <span :class="['status-badge', `status-${booking.status}`]">
        {{ getStatusText(booking.status) }}
      </span>
    </div>

    <div class="card-body">
      <div class="info-row">
        <span class="info-label">👤 Клиент:</span>
        <span class="info-value">{{ booking.client_name || 'Не указан' }}</span>
      </div>
      <div class="info-row">
        <span class="info-label">📅 Заезд:</span>
        <span class="info-value">{{ formatDate(booking.check_in) }}</span>
      </div>
      <div class="info-row">
        <span class="info-label">📅 Выезд:</span>
        <span class="info-value">{{ formatDate(booking.check_out) }}</span>
      </div>
      <div class="info-row">
        <span class="info-label">🛏 Номера:</span>
        <span class="info-value">{{ booking.booking_rooms?.length || 0 }}</span>
      </div>
      <div class="info-row total">
        <span class="info-label">💰 Сумма:</span>
        <span class="info-value">{{ formatPrice(booking.total_amount) }}</span>
      </div>
    </div>

    <div class="card-footer">
      <span class="created-at">
        Создано: {{ formatDate(booking.created_at) }}
      </span>
      <span class="click-hint">Подробнее →</span>
    </div>
  </div>
</router-link>
    </div>

    <div v-else class="empty-state">
      <div class="empty-icon">📭</div>
      <h3>Бронирований не найдено</h3>
      <p>Попробуйте изменить параметры фильтрации или создайте новое бронирование</p>
      <router-link to="/bookings/create" class="btn-create-large">
        ➕ Создать бронирование
      </router-link>
    </div>

    <!-- Пагинация -->
    <div v-if="totalPages > 1" class="pagination">
      <button 
        @click="changePage(currentPage - 1)" 
        :disabled="currentPage === 1"
        class="pagination-btn"
      >
        ← Назад
      </button>
      <span class="pagination-info">
        Страница {{ currentPage }} из {{ totalPages }}
      </span>
      <button 
        @click="changePage(currentPage + 1)" 
        :disabled="currentPage === totalPages"
        class="pagination-btn"
      >
        Вперёд →
      </button>
    </div>
  </div>
</template>

<script setup>
import { ref, onMounted } from 'vue';
import { bookingsApi } from '@/api/bookings';

// Размер страницы задаёт клиент и передаёт его серверу, поэтому число
// страниц считается из фактического размера, а не из «магической» константы.
const PAGE_SIZE = 10;

const bookings = ref([]);
const loading = ref(true);
const loadError = ref('');
const currentPage = ref(1);
const totalPages = ref(1);

const filters = ref({
  status: '',
  search: '',
  ordering: '-created_at'
});

let searchTimeout = null;

function debouncedSearch() {
  clearTimeout(searchTimeout);
  searchTimeout = setTimeout(() => {
    currentPage.value = 1;
    loadBookings();
  }, 500);
}

function applyFilters() {
  currentPage.value = 1;
  loadBookings();
}

function changePage(page) {
  if (page < 1 || page > totalPages.value) return;
  currentPage.value = page;
  loadBookings();
}

async function loadBookings() {
  loading.value = true;
  loadError.value = '';
  try {
    const params = {
      page: currentPage.value,
      page_size: PAGE_SIZE,
      ordering: filters.value.ordering
    };
    
    if (filters.value.status) {
      params.status = filters.value.status;
    }
    
    if (filters.value.search) {
      params.search = filters.value.search;
    }

    const { data } = await bookingsApi.getAll(params);
    bookings.value = data.results ?? (Array.isArray(data) ? data : []);
    totalPages.value = data.count
      ? Math.max(1, Math.ceil(data.count / PAGE_SIZE))
      : 1;
  } catch (e) {
    console.error('Ошибка загрузки бронирований:', e);
    loadError.value = 'Не удалось загрузить список бронирований.';
    bookings.value = [];
  } finally {
    loading.value = false;
  }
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

onMounted(() => {
  loadBookings();
});
</script>

<style src="@/assets/styles/components/bookings-list.css"></style>

<style scoped>
.filters-panel {
  background: white;
  padding: 20px;
  border-radius: 12px;
  box-shadow: 0 2px 12px rgba(0, 0, 0, 0.08);
  margin-bottom: 24px;
  display: grid;
  grid-template-columns: repeat(auto-fit, minmax(250px, 1fr));
  gap: 16px;
}

.filter-group {
  display: flex;
  flex-direction: column;
  gap: 6px;
}

.filter-group label {
  font-weight: 600;
  color: var(--color-text-primary);
  font-size: 0.9rem;
}

.filter-group select,
.filter-group input {
  padding: 10px 14px;
  border: 1px solid var(--color-border);
  border-radius: var(--radius-sm);
  font-size: 1rem;
}

.booking-card {
  cursor: pointer;
}

.pagination {
  display: flex;
  justify-content: center;
  align-items: center;
  gap: 16px;
  margin-top: 32px;
  padding: 20px;
}

.pagination-btn {
  background: var(--gradient-primary);
  color: white;
  border: none;
  padding: 10px 20px;
  border-radius: var(--radius-sm);
  cursor: pointer;
  font-weight: 600;
  transition: all var(--transition-fast);
}

.pagination-btn:hover:not(:disabled) {
  transform: translateY(-2px);
  box-shadow: 0 4px 12px rgba(102, 126, 234, 0.4);
}

.pagination-btn:disabled {
  opacity: 0.5;
  cursor: not-allowed;
}

.pagination-info {
  font-weight: 600;
  color: var(--color-text-primary);
}
</style>