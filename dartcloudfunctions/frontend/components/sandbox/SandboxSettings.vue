<script setup>
import { defineAsyncComponent, ref } from 'vue';

import SettingsSidebar from './SandboxSettingsSidebar.vue';

const SettingsGeneral = defineAsyncComponent(() => import('./SandboxSettingsGeneral.vue'));
const SettingsPassword = defineAsyncComponent(() => import('./SandboxSettingsPassword.vue'));
const SettingsSubscription = defineAsyncComponent(() => import('./SettingsSubscription.vue'));
const SettingsNotifications = defineAsyncComponent(() => import('./SettingsNotifications.vue'));
const SettingsExport = defineAsyncComponent(() => import('./SettingsExport.vue'));
const SettingsUsers = defineAsyncComponent(() => import('./SettingsUsers.vue'));
const SettingsIPRestrictions = defineAsyncComponent(() => import('./SettingsIPRestrictions.vue'));
const SettingsApplications = defineAsyncComponent(() => import('../shared/SettingsApplications.vue'));
const SettingsProviders = defineAsyncComponent(() => import('./SettingsProviders.vue'));
const SettingsSDKs = defineAsyncComponent(() => import('./SettingsSDKs.vue'));

const activeTab = ref('general');

const setActiveTab = (tab) => {
  activeTab.value = tab;
};
</script>

<template>
  <div class="flex bg-white rounded-xl shadow-2xl p-8 max-w-full mx-auto mt-4 mb-8 font-sans">
    <SettingsSidebar
      :activeTab="activeTab"
      :setActiveTab="setActiveTab"
    />

    <section class="flex-grow pl-10">
      <SettingsGeneral v-if="activeTab === 'general'" />
      <SettingsPassword v-else-if="activeTab === 'password'" />
      <SettingsSubscription v-else-if="activeTab === 'subscription'" />
      <SettingsNotifications v-else-if="activeTab === 'notifications'" />
      <SettingsExport v-else-if="activeTab === 'export-backups'" />
      <!-- <SettingsUsers v-else-if="activeTab === 'users-roles'" /> -->
      <SettingsIPRestrictions v-else-if="activeTab === 'ip-restrictions'" />
      <SettingsApplications v-else-if="activeTab === 'applications'" />
      <SettingsProviders v-else-if="activeTab === 'providers'" />
      <SettingsSDKs v-else-if="activeTab === 'sdks'" />
    </section>
  </div>
</template>
