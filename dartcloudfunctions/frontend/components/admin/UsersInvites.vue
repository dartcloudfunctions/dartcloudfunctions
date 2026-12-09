<script setup>
import { ref } from 'vue'

// role options
const roles = ['Admin', 'Viewer', 'Editor']

// user data
const userRoles = ref([
  {
    name: 'User1',
    email: 'user1@example.com',
    role: 'Admin',
    dateAdded: 'May 6, 2024'
  },
  {
    name: 'User2',
    email: 'user2@example.com',
    role: 'Editor',
    dateAdded: 'May 7, 2024'
  },
  {
    name: 'User3',
    email: 'user3@example.com',
    role: 'Viewer',
    dateAdded: 'May 8, 2024'
  }
])
</script>

<template>
  <div class="p-24">
    <!-- ===== Header Section ===== -->
    <section class="mb-4">
      <div class="flex items-center gap-4 pb-2 border-b border-gray-300">
        <h1 class="text-2xl font-semibold">Admins</h1>
        <h1 class="text-2xl font-semibold text-gray-500">Sent</h1>
      </div>
      <p class="mt-2 text-sm text-gray-500">
        Manage your existing team and change roles or permissions.
      </p>
    </section>

    <!-- ===== Add Admin Button ===== -->
    <div class="flex justify-end my-6">
      <button
        class="flex items-center gap-2 px-4 py-2 bg-[#42489E] text-white rounded-lg"
      >
        <span class="pr-1 text-lg leading-none">+</span>
        <span>Add New Admin</span>
      </button>
    </div>

    <!-- ===== Table Wrapper ===== -->
    <div class="bg-white shadow-md rounded-lg p-6 overflow-auto min-w-full">
      <!-- Table Head -->
      <div
        class="grid grid-cols-4 gap-6 mb-4 p-4 text-sm text-gray-500 bg-gray-100 rounded-lg"
      >
        <span class="font-semibold">Name</span>
        <span class="font-semibold">Role</span>
        <span class="font-semibold">Date Added</span>
        <span class="font-semibold">Action</span>
      </div>

      <!-- Table Body -->
      <div
        v-for="(user, idx) in userRoles"
        :key="idx"
        class="grid grid-cols-4 gap-6 p-4 mb-4 items-center"
      >
        <!-- Name + Avatar -->
        <div class="flex items-center gap-4">
          <div
            class="w-12 h-12 shrink-0 rounded-full bg-gray-300 flex items-center justify-center text-white font-bold text-lg"
          >
            {{ user.name.charAt(0).toUpperCase() }}
          </div>
          <div>
            <p class="font-semibold text-blue-500">{{ user.name }}</p>
            <p class="text-sm text-gray-500">{{ user.email }}</p>
          </div>
        </div>

        <!-- Role Dropdown -->
        <div class="relative">
          <select
            v-model="user.role"
            class="w-full px-4 py-2 rounded-lg border border-gray-300 bg-white text-black cursor-pointer appearance-none"
          >
            <option
              v-for="role in roles"
              :key="role"
              :value="role"
            >
              {{ role }}
            </option>
          </select>
          <img
            src="/icons/direc-down.svg"
            alt="dropdown"
            class="absolute right-3 top-1/2 -translate-y-1/2 w-4 h-4 pointer-events-none"
          />
        </div>

        <!-- Date Added -->
        <div>{{ user.dateAdded }}</div>

        <!-- Delete Button -->
        <div>
          <button
            class="flex items-center px-4 py-2 bg-white border border-gray-300 text-red-500 rounded-lg"
          >
            <img
              src="/icons/trash.svg"
              alt="Delete"
              class="w-6 h-6"
            />
          </button>
        </div>
      </div>
    </div>
  </div>
</template>
