<template>
  <div id="app">
    <!-- Показываем Header только если пользователь авторизован -->
    <AppHeader v-if="authStore.isAuthenticated" />
    
    <main class="main-content">
      <router-view />
    </main>
  </div>
</template>

<script setup>
import { useAuthStore } from '@/stores/auth';
import AppHeader from '@/components/AppHeader.vue';

const authStore = useAuthStore();
</script>

<style>
/* Базовый сброс и типографика заданы глобально в assets/styles/global.css —
   здесь остаётся только раскладка корневого контейнера. */
.main-content {
  min-height: calc(100vh - 80px);
}
</style>