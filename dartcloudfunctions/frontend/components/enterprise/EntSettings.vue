<script setup>
import { ref, computed } from "vue";
import { useRouter } from 'vue-router';
import { defineAsyncComponent } from 'vue';
import { logout } from '~/services/auth.js';

// 1. Imports for structural components
import DCFNavbar from '../components/shared/DCFNavbar.vue'; 

// 2. Imports for local settings components
// NOTE: These component files (Subscription, Notifications, etc.) MUST be created.
import SettingsSidebar from './EntSettingsSidebar.vue';
import EntIntegrations from "./EntIntegrations.vue";

const SettingsGeneral = defineAsyncComponent(() => import('./EntSettingsGeneral.vue'));
const SettingsPassword = defineAsyncComponent(() => import('./EntSettingsPsw.vue'));

// ✅ NEW IMPORTS for the new tabs
const SettingsSubscription = defineAsyncComponent(() => import('./SettingsSubscription.vue'));
const SettingsNotifications = defineAsyncComponent(() => import('./SettingsNotifications.vue'));
const SettingsExport = defineAsyncComponent(() => import('./SettingsExport.vue'));
const SettingsIPRestrictions = defineAsyncComponent(() => import('./SettingsIPRestrictions.vue'))
const SettingsApplications = defineAsyncComponent(() => import('../shared/SettingsApplications.vue'));
const SettingsProviders = defineAsyncComponent(() => import('./SettingsProviders.vue'));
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

const navigateToLogin = async () => {
  // Logic for Logout/Help buttons (IDs 5/6)
  globalThis.localStorage.removeItem('enterprise_signed_up');
  globalThis.localStorage.removeItem('sandbox_started');
  globalThis.localStorage.removeItem('login_locked');
  await logout().catch(() => {});
  router.push('/login');
};

// --- Settings Panel Logic (Local tab switching) ---
// ✅ Default tab is 'general'
const activeTab = ref("general"); 
</script>

<template>
  <div class="flex">
    
    <DCFSidebar 
      :setActive="setActiveRoute" 
      :activeButton="activeAppButton" 
      :navigateToLogin="navigateToLogin"
    />

    <div class="flex-1 mx-auto max-w-[1190px] ml-50 min-h-screen">
      
      <DCFNavbar />

      <div class="p-6">
        
        <div class="flex bg-white rounded-xl shadow-2xl p-8 max-w-full mx-auto mt-4 mb-8 font-sans">
          
          <!-- This component now contains all the new links -->
          <SettingsSidebar 
            :activeTab="activeTab" 
            :setActiveTab="(tab) => activeTab = tab" 
          />


          <section class="flex-grow pl-10">
            <SettingsGeneral v-if="activeTab === 'general'" />
            <SettingsPassword v-else-if="activeTab === 'password'" />
            <SettingsSubscription v-else-if="activeTab === 'subscription'" />
            <SettingsNotifications v-else-if="activeTab === 'notifications'" />
            <SettingsExport v-else-if="activeTab === 'export-backups'" />
             <SettingsIPRestrictions v-else-if="activeTab === 'ip-restrictions'" />
            <SettingsApplications v-else-if="activeTab === 'applications'" />
            <SettingsProviders v-else-if="activeTab === 'providers'" />
          </section>
        </div>
      </div>
    </div>
  </div>
</template>
