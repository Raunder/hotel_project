import { fileURLToPath, URL } from 'node:url'

import { defineConfig } from 'vite'
import vue from '@vitejs/plugin-vue'
import vueDevTools from 'vite-plugin-vue-devtools'

// Проект использует один конфиг — vite.config.js. Файл vite.config.ts был
// дублем: Vite выбирает первый существующий из DEFAULT_CONFIG_FILES, где
// vite.config.js идёт раньше, поэтому настройки из .ts не применялись.
export default defineConfig({
  plugins: [vue(), vueDevTools()],
  resolve: {
    alias: {
      '@': fileURLToPath(new URL('./src', import.meta.url)),
    },
  },
})
