<template>
  <header class="app-header">
    <div class="header-content">
      <div class="logo">
        <span class="logo-icon">🏨</span>
        <span class="logo-text">Система бронирования</span>
      </div>
      
      <nav class="nav-menu">
        <router-link to="/bookings" class="nav-link">
          📋 Бронирования
        </router-link>
        <router-link to="/bookings/create" class="nav-link">
          ➕ Создать бронь
        </router-link>
      </nav>

        <!-- Замените блок user-actions на этот -->
        <div class="user-actions">
        <router-link to="/profile" class="user-info-link">
            👤 {{ username }}
        </router-link>
        <button @click="logout" class="btn-logout">
            🚪 Выйти
        </button>
        </div>
    </div>
  </header>
</template>

<script setup>
import { computed } from 'vue';
import { useRouter } from 'vue-router';
import { useAuthStore } from '@/stores/auth';

const router = useRouter();
const authStore = useAuthStore();

const username = computed(() => authStore.username || 'Пользователь');

function logout() {
  authStore.logout();
  router.push({ name: 'login' });
}
</script>


<!-- Импортируем стили из отдельного файла -->
<style src="@/assets/styles/components/header.css"></style>