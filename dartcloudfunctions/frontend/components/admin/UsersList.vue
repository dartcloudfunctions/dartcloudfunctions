<script setup>
import { ref } from 'vue'
import eyeVisibleIcon from '/icons/eye_visible.svg'
import eyeSlashIcon from '/icons/eye_slash.svg'
import UserDetails from './UsersDetails.vue'

// ---- Reactive State ----
const showModal = ref(false)
const showUserDetails = ref(false)
const name = ref('')
const email = ref('')
const password = ref('')
const isPasswordVisible = ref(false)

// ---- Handlers ----
const togglePasswordVisibility = () => {
  isPasswordVisible.value = !isPasswordVisible.value
}

const openUserDetails = () => {
  showUserDetails.value = true
}

const closeUserDetails = () => {
  showUserDetails.value = false
}

const goBack = () => {
  showUserDetails.value = false
}
</script>

<template>
  <div class="p-24 relative">
    <!-- ===== User Details View ===== -->
    <UserDetails
      v-if="showUserDetails"
      @close="closeUserDetails"
      @goBack="goBack"
    />

    <!-- ===== User List View ===== -->
    <div
      v-if="!showUserDetails"
      class="bg-white p-6 rounded-lg shadow-md"
    >
      <!-- Top Controls -->
      <div class="flex justify-end mb-6">
        <button
          @click="showModal = true"
          class="flex items-center gap-2 px-4 py-2 bg-[#42489E] text-white rounded-lg"
        >
          Add User
        </button>
      </div>

      <!-- Header Row -->
      <div class="flex justify-between items-center mb-6">
        <h1 class="text-2xl font-semibold">List of Users</h1>

        <div class="flex items-center gap-4">
          <!-- Filter -->
          <button
            class="flex items-center gap-2 px-4 py-2 rounded-lg border border-gray-200 text-black"
          >
            <img src="/icons/filter.svg" class="w-6 h-6" alt="Filter" />
            <span>Filter</span>
            <img src="/icons/direc-down.svg" class="w-6 h-6" alt="Down" />
          </button>

          <!-- Date Selector -->
          <button
            class="flex items-center gap-2 px-4 py-2 rounded-lg border border-gray-200 text-black"
          >
            <img src="/icons/calendar.svg" class="w-6 h-6" alt="Calendar" />
            <span>This Month</span>
            <img src="/icons/direc-down.svg" class="w-6 h-6" alt="Down" />
          </button>
        </div>
      </div>

      <!-- Table Head -->
      <div
        class="grid grid-cols-5 gap-6 mb-4 p-4 text-sm text-gray-500 bg-gray-100 rounded-lg"
      >
        <span class="font-semibold">Username</span>

        <div class="flex gap-2 items-center">
          <span class="font-semibold">Type</span>
          <img src="/icons/q-mark.svg" class="w-4 h-5" alt="Info" />
        </div>

        <span class="font-semibold">Joined At</span>
        <span class="font-semibold">Total Functions</span>
        <span class="font-semibold">Actions</span>
      </div>

      <!-- Table Rows -->
      <div
        v-for="i in 8"
        :key="i"
        class="grid grid-cols-5 gap-6 p-4 mb-4 items-center"
      >
        <!-- Username -->
        <div class="flex items-center gap-2">
          <div
            class="w-10 h-10 rounded-full bg-gray-300 flex items-center justify-center"
          >
            <span class="text-white font-semibold">U</span>
          </div>
          <p class="text-blue-500">User {{ i }}</p>
        </div>

        <!-- Type -->
        <div>
          <span
            class="px-3 py-1 text-xs rounded-full bg-[#B3D8EA] text-[#42489E]"
            >Enterprise</span
          >
        </div>

        <!-- Joined -->
        <div>2021-28-12 12:00 EST</div>

        <!-- Total Functions -->
        <div>12</div>

        <!-- Actions -->
        <div>
          <button
            @click="openUserDetails"
            class="flex items-center justify-start"
          >
            <img src="/icons/dot-three.svg" alt="Menu" class="w-6 h-6" />
          </button>
        </div>
      </div>
    </div>

    <!-- ===== Modal (Add User) ===== -->
    <div
      v-if="showModal"
      class="fixed inset-0 flex items-center justify-center bg-black bg-opacity-50"
    >
      <div class="w-96 bg-white p-6 rounded-lg shadow-lg">
        <h2 class="text-xl font-semibold pb-4 mb-4">Add User</h2>

        <!-- Name Input -->
        <div class="mb-4">
          <label class="block text-sm font-medium text-gray-700 mb-2"
            >Name</label
          >
          <input
            v-model="name"
            type="text"
            placeholder="Name"
            class="w-full p-2 border border-gray-300 bg-gray-50 rounded-lg"
          />
        </div>

        <!-- Email Input -->
        <div class="mb-4">
          <label class="block text-sm font-medium text-gray-700 mb-2"
            >Email</label
          >
          <input
            v-model="email"
            type="email"
            placeholder="Write your email"
            class="w-full p-2 border border-gray-300 bg-gray-50 rounded-lg"
          />
        </div>

        <!-- Password Input -->
        <div class="mb-4">
          <label class="block text-sm font-medium text-gray-700 mb-2"
            >Password</label
          >
          <div class="relative w-full">
            <input
              v-model="password"
              :type="isPasswordVisible ? 'text' : 'password'"
              placeholder="Enter your password"
              class="w-full p-2 border border-gray-300 bg-gray-50 rounded-lg"
            />
            <button
              type="button"
              @click="togglePasswordVisibility"
              class="absolute right-0 inset-y-0 pr-3 flex items-center text-gray-500"
            >
              <img
                :src="isPasswordVisible ? eyeVisibleIcon : eyeSlashIcon"
                alt="Toggle visibility"
                width="28"
                height="28"
              />
            </button>
          </div>
        </div>

        <!-- Modal Actions -->
        <div class="flex justify-end gap-2">
          <button
            @click="showModal = false"
            class="px-4 py-2 bg-gray-300 text-black rounded-lg"
          >
            Cancel
          </button>
          <button class="px-4 py-2 bg-[#42489E] text-white rounded-lg">
            Save
          </button>
        </div>
      </div>
    </div>
  </div>
</template>

<style scoped>
button {
  cursor: pointer;
}
</style>
