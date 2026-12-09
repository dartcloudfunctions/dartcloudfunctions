<script setup>
import { defineProps } from 'vue';

defineProps({
  activeTab: String,
  setActiveTab: Function,
});

const tabs = [
  { key: 'general', title: 'General' },
  { key: 'password', title: 'Password' },
  { key: 'subscription', title: 'Subscription' },
  { key: 'notifications', title: 'Notifications' },
  { key: 'ip-restrictions', title: 'IP Restrictions' },
  { key: 'export-backups', title: 'Export & Backups' },
  { key: 'applications', title: 'Applications' },
  { key: 'providers', title: 'Providers' },
  { key: 'sdks', title: 'SDKs' },
  // { key: 'users-roles', title: 'Users & Roles' },
];
</script>

<template>
  <aside class="w-[300px] px-6 border-r border-gray-200 pt-8">
    <h2 class="text-xl font-semibold text-gray-800 mb-2">Setting</h2>

    <p class="text-sm text-gray-500 mb-6">
      View and edit your personal informations, teams, plans and more.
    </p>

    <div class="relative mb-6">
      <input
        type="text"
        placeholder="Search Setting..."
        class="w-full py-2 pl-10 pr-10 text-sm border border-gray-300 rounded-lg 
               focus:outline-none focus:ring-1 focus:ring-gray-300"
      />

      <svg
        class="w-4 h-4 absolute left-3 top-1/2 -translate-y-1/2 text-gray-400"
        fill="none"
        stroke="currentColor"
        viewBox="0 0 24 24"
      >
        <path
          stroke-linecap="round"
          stroke-linejoin="round"
          stroke-width="2"
          d="M21 21l-6-6m2-5a7 7 0 11-14 0 7 7 0 0114 0z"
        />
      </svg>

      <span
        class="absolute right-3 top-1/2 -translate-y-1/2 text-xs text-gray-500 font-semibold"
      >
        ⌘1
      </span>
    </div>

    <nav class="space-y-1">
      <button
        v-for="tab in tabs"
        :key="tab.key"
        @click="setActiveTab(tab.key)"
        class="flex items-center w-full text-left rounded-lg py-3 px-3 transition"
        :class="
          activeTab === tab.key
            ? 'bg-gray-100 text-gray-900 font-medium'
            : 'text-gray-500 hover:bg-gray-50 hover:text-gray-900'
        "
      >
        <span>{{ tab.title }}</span>
      </button>
    </nav>
  </aside>
</template>
