import './assets/main.css';
import 'shepherd.js/dist/css/shepherd.css';
import { createApp } from 'vue';
import { createPinia } from 'pinia';
import App from './App.vue';
import router from './router';
import Toast from 'vue3-toastify';
import 'vue3-toastify/dist/index.css';

async function loadFrontendConfig() {
  const res = await   globalThis.fetch('/api/frontend-config');
  if (!res.ok) throw new Error('Failed to load config from backend');
  return await res.json();
}

(async () => {
  try {
    const config = await loadFrontendConfig();
    const app = createApp(App);

    // Make config globally accessible
    app.provide('frontendConfig', config);

    app.use(createPinia());
    app.use(router);
    app.use(Toast);

    app.mount('#app');
      globalThis.console.log('✅ Frontend config loaded:', config);
  } catch (e) {
     globalThis. console.error('❌ Failed to start app:', e);
  }
})();
