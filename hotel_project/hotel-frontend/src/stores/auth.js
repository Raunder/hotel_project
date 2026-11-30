import { defineStore } from 'pinia';
import { ref, computed } from 'vue';
import { authApi } from '@/api/auth';

export const useAuthStore = defineStore('auth', () => {
  const accessToken = ref(localStorage.getItem('access_token') || null);
  const refreshToken = ref(localStorage.getItem('refresh_token') || null);
  const username = ref(localStorage.getItem('username') || null);

  const isAuthenticated = computed(() => !!accessToken.value);

  async function login(user, password) {
    const { data } = await authApi.login(user, password);
    accessToken.value = data.access;
    refreshToken.value = data.refresh;
    username.value = user; // Сохраняем username
    localStorage.setItem('access_token', data.access);
    localStorage.setItem('refresh_token', data.refresh);
    localStorage.setItem('username', user);
  }

  function logout() {
    accessToken.value = null;
    refreshToken.value = null;
    username.value = null;
    localStorage.removeItem('access_token');
    localStorage.removeItem('refresh_token');
    localStorage.removeItem('username');
  }

  return { accessToken, refreshToken, username, isAuthenticated, login, logout };
});