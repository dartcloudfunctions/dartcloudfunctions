<script setup>
import { ref } from 'vue';
import Filter from '~/assets/icons/filter.svg'
import DirecDownIcon from '~/assets/icons/direc-down.svg'
import CalendarIcon from '~/assets/icons/calendar.svg'
import QMark from '~/assets/icons/q-mark.svg'
import DotThreeIcon from '~/assets/icons/dot-three.svg'
import ArrowDownIcon from '~/assets/icons/arrow-down.svg'


const showModal = ref(false);
;

const showUserDetails = ref(false);

// Track which tab is active
const selectedTab = ref('Deployed'); 



const openUserDetails = () => {
  showUserDetails.value = true;
};

const closeUserDetails = () => {
  showUserDetails.value = false;
};

const goBack = () => {
  showUserDetails.value = false;
};

const selectTab = (tab) => {
  selectedTab.value = tab;
};
</script>

<template>
  <div class="p-24 relative">
    <!-- Conditionally render UserDetails component -->
    <UserDetails v-if="showUserDetails" @close="closeUserDetails" @goBack="goBack" />
      <!-- Title -->
      <h1 class="text-3xl font-bold">Schedules</h1>
    <div class="pb-2"></div>
    <p class="text-gray-400 mt-2">Here you can manage and review your scheduled functions.</p>
    <div class="pb-4"></div>

    <div v-if="!showUserDetails" class="bg-white shadow-md rounded-lg p-6">
      

      <!-- Top Buttons (Deployed/Draft Toggle + Create Function) -->
      <div class="flex justify-between items-center mb-6">
        <div class="flex gap-4">
          <span 
            class="cursor-pointer px-4 py-2 rounded-lg text-gray-500" 
            :class="{ 'text-green-600 font-semibold': selectedTab === 'Deployed' }" 
            @click="selectTab('Deployed')">
            Deployed
          </span>
          <span 
            class="cursor-pointer px-4 py-2 rounded-lg text-gray-500" 
            :class="{ 'text-green-600 font-semibold': selectedTab === 'Draft' }" 
            @click="selectTab('Draft')">
            Draft
          </span>
        </div>

        <button 
          @click="showModal = true" 
          class="px-4 py-2 bg-[#42489E] text-white rounded-lg gap-2">
          Create Schedule
        </button>
      </div>

      <div class="pb-4"></div>
      
      <!-- List of Users -->
      <div class="flex justify-between items-center mb-6">
        <h1 class="text-2xl font-semibold">List of Users</h1>
        <div class="flex items-center gap-4">
          <button class="flex border-gray-200 border-1 items-center px-4 py-2 text-black rounded-lg gap-2">
            <img :src="Filter" alt="Filter" class="w-6 h-6" />
            <span>Filter</span>
            <img :src="DirecDownIcon" alt="Down" class="w-6 h-6" />
          </button>
          <button class="border-gray-200 border-1 flex items-center px-4 py-2 text-black rounded-lg gap-2">
            <img :src="CalendarIcon" alt="Calendar" class="w-6 h-6" />
            <span>This Month</span>
            <img :src="DirecDownIcon" alt="Down" class="w-6 h-6" />
          </button>
        </div>
      </div>
      
      <div class="pb-4"></div>
      
      <div class="grid grid-cols-5 gap-6 text-sm text-gray-500 mb-4 bg-gray-100 p-4 rounded-lg">
        <div class="font-semibold">Function Name</div>
        <div class="flex items-center gap-2">
          <div class="font-semibold">Last Changed by</div>
          <img :src="QMark" alt="QMark" class="w-4 h-5" />
        </div>
        <div class="font-semibold">Created At</div>
        <div class="font-semibold">Event</div>
        <div class="font-semibold">Actions</div>
      </div>

      <div v-for="i in 8" :key="i" class="grid grid-cols-5 gap-6 mb-4 p-4">
            <div>NameSAAS</div>
            <div class="flex items-center gap-2">

        <div class="w-10 h-10 rounded-full bg-gray-300 flex items-center justify-center">
            <span class="text-white font-semibold">U</span>
        </div>
        <div class="text-blue-500">User {{ i }}
        </div>
        </div>

        <div>2021-28-12 12:00 EST</div>
        <div>No Event</div>
        <div>
          <button @click="openUserDetails" class="flex items-center">
            <img :src="DotThreeIcon" alt="dots" class="w-6 h-6" />
          </button>
        </div>
      </div>
    </div>

<!-- Modal (Create a Scheduled Invocation) -->
<div v-if="showModal" class="fixed inset-0 flex items-center justify-center bg-black bg-opacity-50">
  <div class=" bg-white p-12 rounded-lg shadow-lg">
    

    <h2 class="pb-2 text-xl font-semibold text-gray-900">Create a Scheduled Invocation</h2>
    <p class="text-gray-600 pb-4">Please enter the information below</p>
    
    <!-- Select Function -->
    <div class="mb-4">
      <label class="pt-8 block text-gray-700 text-sm font-medium mb-2">Select Function</label>
      <div class="relative">
        <input type="text" class="w-full p-2 border border-gray-300 bg-gray-50 rounded-lg" placeholder="Function Name" readonly />
        <button class="absolute inset-y-0 right-0 pr-3 flex items-center text-gray-500">
          <img :src="ArrowDownIcon" alt="Dropdown" width="20" height="20" />
        </button>
      </div>
    </div>
    
    <!-- Scheduling Options (Day of Month, Month, Day of Week) -->
    <div class="grid grid-cols-3 gap-4 pt-8">
      <div>
        <label class="block text-gray-700 text-sm font-medium mb-2">Day of Month</label>
        <input type="number" class="w-full p-2 border border-gray-300 bg-gray-50 rounded-lg" placeholder="1-31" />
      </div>
      <div>
        <label class="block text-gray-700 text-sm font-medium mb-2">Month</label>
        <input type="text" class="w-full p-2 border border-gray-300 bg-gray-50 rounded-lg" placeholder="January" />
      </div>
      <div>
        <label class="block text-gray-700 text-sm font-medium mb-2">Day of Week</label>
        <input type="text" class="w-full p-2 border border-gray-300 bg-gray-50 rounded-lg" placeholder="Monday" />
      </div>
    </div>
    
    <!-- Action Buttons -->
    <div class="flex justify-end gap-2 pt-12 mt-4">
      <button @click="showModal = false" class="px-4 py-2 bg-gray-300 text-black rounded-lg">Cancel</button>
      <button class="px-4 py-2 bg-[#42489E] text-white rounded-lg">Create Schedule</button>
    </div>
  </div>
</div>

    
  </div>
</template>
