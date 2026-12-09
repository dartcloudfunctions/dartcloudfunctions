<template>
  <div class="p-6 bg-white rounded-lg shadow-lg">
    <!-- === Header Section === -->
    <div class="mb-4 flex justify-between items-center">
      <h2 class="text-xl font-semibold">Users List / Profile</h2>

      <div class="flex gap-4 items-center">
        <!-- Back Button -->
        <button
          class="px-4 py-2 bg-gray-300 text-black rounded-lg"
          @click="$emit('goBack')"
        >
          Go Back
        </button>

        <!-- Delete User -->
        <button
          class="px-4 py-2 bg-red-600 text-white rounded-lg"
          @click="$emit('close')"
        >
          Delete User
        </button>
      </div>
    </div>

    <!-- === Profile Section === -->
    <div class="font-semibold mb-4">Profile</div>

    <div class="grid grid-cols-2 gap-6">
      <!-- Left Side: Profile Card -->
      <div class="relative w-full p-6 rounded-lg bg-white">
        <!-- Decorative top half -->
        <div class="absolute top-0 left-0 w-full h-1/2 bg-[#B3D8EA] rounded-t-lg"></div>

        <!-- Avatar + Info -->
        <div
          class="absolute inset-x-0 top-1/2 transform -translate-y-1/2 flex flex-col items-center z-10"
        >
          <!-- Avatar -->
          <div
            class="w-24 h-24 bg-gray-300 rounded-full flex items-center justify-center text-white text-xl font-semibold"
          >
            U
          </div>

          <!-- Name + Email -->
          <div class="mt-4 flex flex-col items-center">
            <p class="font-semibold">{{ user?.name || '—' }}</p>
            <p class="text-gray-500">{{ user?.email || '—' }}</p>
          </div>

          <!-- ✅ USER ROLE DROPDOWN (PASTE HERE) -->
          <div class="mt-4 flex flex-col items-center">
            <label class="block text-sm font-semibold mb-2">User Role</label>

            <select
              class="w-64 p-2 border rounded-md"
              :value="user?.role"
              @change="(e) => {
                console.log('ROLE DROPDOWN CHANGED:', e.target.value)
                $emit('updateRole', e.target.value)
              }"

            >
              <option value="owner">Owner</option>
              <option value="admin">Admin</option>
              <option value="editor">Editor</option>
              <option value="viewer">Viewer</option>
            </select>
          </div>

        </div>
      </div>

      <!-- Right Side: Stats Grid -->
      <div class="grid grid-cols-2 gap-6">
        <div class="bg-white p-4 rounded-lg shadow-md">
          <p class="font-semibold">Total Functions</p>
          <p>201</p>
          <p class="text-gray-500">Functions</p>
        </div>

        <div class="bg-white p-4 rounded-lg shadow-md">
          <p class="font-semibold">Deployed Functions</p>
          <p>101</p>
          <p class="text-gray-500">Deployed Functions</p>
        </div>

        <div class="bg-white p-4 rounded-lg shadow-md">
          <p class="font-semibold">Total Invocation</p>
          <p>124</p>
          <p class="text-gray-500">Invocations</p>
        </div>

        <div class="bg-white p-4 rounded-lg shadow-md">
          <p class="font-semibold">Total Alert</p>
          <p>113</p>
          <p class="text-gray-500">Alert</p>
        </div>
      </div>
    </div>

    <!-- === Function List Section === -->
    <div class="mt-6 bg-white p-4 rounded-lg shadow-md">
      <div class="flex justify-between items-center mb-4">
        <p class="font-semibold">List of Functions</p>

        <div class="flex gap-4 items-center">
          <!-- Filter -->
          <button
            class="flex items-center gap-2 px-4 py-2 bg-white text-black rounded-lg shadow-md"
          >
            <img :src="Filter" alt="Filter" class="w-6 h-6" />
            <span>Filter</span>
            <img :src="DirecDownIcon" alt="Down" class="w-6 h-6" />
          </button>

          <!-- Calendar -->
          <button
            class="flex items-center gap-2 px-4 py-2 bg-white text-black rounded-lg shadow-md"
          >
            <img :src="CalendarIcon" alt="Calendar" class="w-6 h-6" />
            <span>This Month</span>
            <img :src="DirecDownIcon" alt="Down" class="w-6 h-6" />
          </button>
        </div>
      </div>

      <div class="pb-4"></div>

      <!-- Table Header -->
      <div
        class="grid grid-cols-4 gap-6 text-sm text-gray-500 mb-4 bg-gray-300 p-4 rounded-lg"
      >
        <div class="font-semibold">Function Name</div>

        <div class="font-semibold">
          Last Changed By
          <img
            :src="QMark"
            alt="QMark"
            class="w-4 h-5 inline-block"
          />
        </div>

        <div class="font-semibold">Created At</div>
        <div class="font-semibold">Event</div>
      </div>

      <!-- Example Rows -->
      <div
        v-for="i in 4"
        :key="i"
        class="grid grid-cols-4 gap-6 p-4 mb-4"
      >
        <div class="flex items-center gap-2">
          <div
            class="w-10 h-10 bg-gray-300 rounded-full flex items-center justify-center"
          >
            <span class="text-white font-semibold">U</span>
          </div>
          <p class="font-semibold">User {{ i }}</p>
        </div>

        <div>John Doe</div>
        <div>2021-28-12 12:00 EST</div>
        <div>No Event</div>
      </div>
    </div>
  </div>
</template>

<script setup>
  import Filter from '~/assets/icons/filter.svg'
  import DirecDownIcon from '~/assets/icons/direc-down.svg'
  import CalendarIcon from '~/assets/icons/calendar.svg'
  import QMark from '~/assets/icons/q-mark.svg'

    // Props and Emits
    defineProps({
      user: Object
    })

    defineEmits(['close', 'goBack', 'updateRole'])

</script>

<style scoped>
button {
  cursor: pointer;
}
</style>
