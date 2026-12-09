<script setup>
import { ref, shallowRef } from 'vue';
import StanSchedules from './StanSchedules.vue';
import StanLogs from './StanLogs.vue';
import StanCreateFunc from './CreateAndEditFunc/StanCreateFunc.vue';
import EntSettingsPlan from '../shared/SettingsPlan.vue'; // The view you want to show on Upgrade Plan

const showUserDetails = ref(false);
const selectedTab = ref('Deployed');
const activeComponent = shallowRef(null);

const closeUserDetails = () => {
  showUserDetails.value = false;
};

const goBack = () => {
  showUserDetails.value = false;
};

const selectTab = (tab) => {
  selectedTab.value = tab;
};

// Actions Dropdown logic
const showDropdown = ref(null);
const menuOptions = [
  { label: 'Schedules', action: 'Schedules' },
  { label: 'Logs', action: 'Logs' },
  { label: 'Redeploy function', action: 'Redeploy' },
  { label: 'Undeploy function', action: 'Undeploy' },
  { label: 'View function', action: 'View' }
];

const toggleDropdown = (index) => {
  showDropdown.value = showDropdown.value === index ? null : index;
};

const selectAction = (action) => {
  if (action === 'Schedules') activeComponent.value = StanSchedules;
  else if (action === 'Logs') activeComponent.value = StanLogs;
  else if (action === 'View') activeComponent.value = EntSettingsPlan;
  showDropdown.value = null;
};

// Optional reusable view switcher
const switchView = (view) => {
  if (view === 'Plan') activeComponent.value = EntSettingsPlan;
};
</script>

<template>
  <div class="bg-white p-12 rounded-lg min-w-[320px] max-w-full">
    <div class="pb-24"></div>

    <UserDetails v-if="showUserDetails" @close="closeUserDetails" @goBack="goBack" />
    <component v-if="activeComponent" :is="activeComponent" />

    <div v-if="!showUserDetails && !activeComponent">
      <h1 class="text-3xl font-bold">Functions</h1>
      <div class="pb-2"></div>
      <p class="text-gray-400 mt-2">Here you can manage and review your deployed and draft functions.</p>
      <div class="pb-4"></div>

      <div class="flex justify-between items-center mb-6">
        <div class="flex gap-4">
          <span
            class="cursor-pointer py-2 rounded-lg text-gray-500"
            :class="{ 'text-green-600 font-semibold': selectedTab === 'Deployed' }"
            @click="selectTab('Deployed')"
          >
            Deployed
          </span>
          <span
            class="cursor-pointer py-2 rounded-lg text-gray-500"
            :class="{ 'text-green-600 font-semibold': selectedTab === 'Draft' }"
            @click="selectTab('Draft')"
          >
            Draft
          </span>
        </div>

        <button @click="activeComponent = StanCreateFunc" class="px-4 py-2 bg-[#42489E] text-white rounded-lg gap-2">
          Create Function
        </button>
      </div>

      <div class="pb-4"></div>

      <!-- Function Table Section -->
      <div class="mt-6 bg-white p-4 rounded-sm outline-1 outline-gray-200">
        <div class="flex justify-between items-center mb-4">
          <h1 class="text-lg">List of Functions</h1>
          <div class="flex items-center gap-4">
            <button class="flex items-center px-4 py-2 text-black bg-white rounded-sm outline-1 outline-gray-200 gap-2">
              <img src="/icons/filter.svg" alt="Filter" class="w-6 h-6" />
              <span class="text-sm sm:text-base">Filter</span>
              <img src="/icons/direc-down.svg" alt="Down" class="w-6 h-6" />
            </button>
            <button class="flex items-center px-4 py-2 text-black bg-white rounded-sm outline-1 outline-gray-200 gap-2">
              <img src="/icons/calendar.svg" alt="Calendar" class="w-6 h-6" />
              <span class="text-sm sm:text-base">This Month</span>
              <img src="/icons/direc-down.svg" alt="Down" class="w-6 h-6" />
            </button>
          </div>
        </div>

        <div class="pt-4"></div>

        <!-- Table of Functions -->
        <div class="bg-[#FAFAFA] p-4 rounded-lg overflow-x-auto">
          <div class="grid grid-cols-[3fr_3fr_3fr_3fr_2.5fr_3fr] gap-6 text-sm font-semibold text-gray-700">
            <div>Function Name</div>
            <div>Last Changed By</div>
            <div>Created At</div>
            <div>Event</div>
            <div>Status</div>
            <div>Actions</div>
          </div>
        </div>

        <!-- Mock Row -->
        <div v-for="i in 1" :key="i" class="grid grid-cols-6 gap-6 p-4 border-b border-gray-200">
          <div> Function C{{ i }}</div>
          <div class="flex items-center gap-3 min-w-0">
            <div class="w-8 h-8 sm:w-10 sm:h-10 rounded-full bg-gray-300 flex items-center justify-center flex-shrink-0">
              <span class="text-white font-semibold text-sm sm:text-base">U</span>
            </div>
            <div class="text-[#42489E] whitespace-nowrap overflow-hidden text-ellipsis">User {{ i }}</div>
          </div>
          <div>2021-28-12 12:00 EST</div>
          <div>No Event</div>
          <div class="flex items-center gap-2">
            <span class="bg-[#019270] text-white rounded-full md:text-[10px] sm:px-4 sm:py-2 px-2 py-0.5 truncate">
              In Production
            </span>
          </div>
          <div class="relative">
            <button @click="toggleDropdown(i)" class="flex items-center">
              <img src="/icons/dot-three.svg" alt="dots" class="w-6 h-6" />
            </button>
            <div
              v-if="showDropdown === i"
              class="absolute right-0 bg-white rounded-md mt-2 w-48 z-10 border border-gray-200"
            >
              <ul class="text-sm text-gray-700">
                <li v-for="(option, index) in menuOptions" :key="index">
                  <button @click="selectAction(option.action)" class="w-full text-left px-4 py-2">
                    {{ option.label }}
                  </button>
                  <div v-if="index !== menuOptions.length - 1" class="mx-auto my-1 w-4/5 border-t border-gray-300"></div>
                </li>
              </ul>
            </div>
          </div>
        </div>
      </div>

      <!-- Upgrade Plan Section -->
      <div class="pt-24"></div>
      <div class="flex flex-col items-center justify-center gap-4 bg-white p-6">
        <img src="/icons/Crown.png" alt="Crown" />
        <div class="text-center text-xl font-bold pb-4">
          Upgrade To Access the full features and create more functions
        </div>
        <button
          @click="switchView('Plan')"
          class="px-4 py-2 text-white bg-[#42489E] rounded-sm outline-1 outline-gray-200"
        >
          Upgrade Plan
        </button>
      </div>
      <!-- Upgrade Plan Section End -->

    </div>
  </div>
</template>
