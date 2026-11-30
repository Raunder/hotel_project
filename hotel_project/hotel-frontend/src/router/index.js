import { createRouter, createWebHistory } from 'vue-router';
import { useAuthStore } from '@/stores/auth';

// 1. Убедитесь, что этот импорт есть!
import BookingDetailView from '@/views/BookingDetailView.vue'; 

const routes = [
  { path: '/login', name: 'login', component: () => import('@/views/LoginView.vue') },
  {
    path: '/bookings',
    name: 'bookings',
    component: () => import('@/views/BookingsListView.vue'),
    meta: { requiresAuth: true },
  },
  {
    path: '/bookings/create',
    name: 'booking-create',
    component: () => import('@/views/BookingCreateView.vue'),
    meta: { requiresAuth: true },
  },
  // 2. Убедитесь, что этот маршрут есть!
  {
    path: '/bookings/:id',
    name: 'booking-detail', // <-- Это имя должно точно совпадать с :to="{ name: 'booking-detail' }"
    component: BookingDetailView,
    meta: { requiresAuth: true },
  },
  {
    path: '/profile',
    name: 'profile',
    component: () => import('@/views/ProfileView.vue'),
    meta: { requiresAuth: true },
  },
  { path: '/', redirect: '/bookings' },
];

const router = createRouter({
  history: createWebHistory(),
  routes,
});

router.beforeEach((to) => {
  const authStore = useAuthStore();
  
  // Если маршрут требует авторизации, а пользователь не вошел в систему
  if (to.meta.requiresAuth && !authStore.isAuthenticated) {
    return { name: 'login' }; // Возвращаем объект маршрута вместо next({ name: 'login' })
  }
  
  // Если всё в порядке, разрешаем переход (аналог next())
  return true;
});

export default router;