<script setup>
import { ref, onMounted } from "vue";
import { useRouter } from 'vue-router';
import { defineAsyncComponent } from 'vue';

// 1. Imports for structural components
import DCFNavbar from '../components/shared/DCFNavbar.vue'; 

// 2. Imports for local settings components
import SettingsSidebar from './AdminSettingsSidebar.vue';
const SettingsGeneral = defineAsyncComponent(() => import('./AdminSettingsGeneral.vue'));
const SettingsPassword = defineAsyncComponent(() => import('./AdminSettingsPassword.vue'));

import { useAdminSettings } from '@/composables/useAdminSettings';

const { settings, loadingSettings, settingsError, fetchUserSettings } = useAdminSettings()

import { watchEffect } from 'vue'

watchEffect(() => {
  const userId = localStorage.getItem('adminId')

  if (userId) {
    console.log("Fetching with adminId:", userId)
    fetchUserSettings(userId)
  }
})


const router = useRouter();

// 1. Map button IDs (1-4) to top-level application routes
const ROUTE_MAP = {
  1: '/dashboard', 2: '/stack', 3: '/wallet', 4: '/settings',
};

// --- App Sidebar Logic (Top-level navigation control) ---
const activeAppButton = ref(4); 

const setActiveRoute = (id) => {
  activeAppButton.value = id;
  const routePath = ROUTE_MAP[id];
  
  if (routePath) {
    router.push(routePath);
  }
};

const navigateToLogin = () => {
  // Logic for Logout/Help buttons (IDs 5/6)
  globalThis.localStorage.removeItem('enterprise_signed_up');
  globalThis.localStorage.removeItem('sandbox_started');
  globalThis.localStorage.removeItem('login_locked');
  router.push('/login');
};

// --- Settings Panel Logic (Local tab switching) ---
const activeTab = ref("general"); 
</script>

<template>
  <div class="flex">
    
    <DCFSidebar 
      :setActive="setActiveRoute" 
      :activeButton="activeAppButton" 
      :navigateToLogin="navigateToLogin"
    />

    <div class="flex-1 mx-auto max-w-[1170px] ml-28 min-h-screen">
      
      <DCFNavbar />

      <div class="p-6">
        
        <div class="flex bg-white rounded-xl shadow-2xl p-8 max-w-full mx-auto mt-4 mb-8 font-sans">
          
          <SettingsSidebar 
            :activeTab="activeTab" 
            :setActiveTab="(tab) => activeTab = tab" 
          />

          <section class="flex-grow pl-10">
            <SettingsGeneral
              v-if="activeTab === 'general'"
              :settings="settings"
              :loading="loadingSettings"
              :error="settingsError"
            />

            <SettingsPassword v-else-if="activeTab === 'password'" />
          </section>
        </div>
      </div>
    </div>
  </div>
</template>