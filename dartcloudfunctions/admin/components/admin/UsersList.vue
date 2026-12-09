<script setup>
import { ref, onMounted } from 'vue'
import UserDetails from './UsersDetails.vue'
import { useAdminUsers } from '@/composables/useAdminUsers'
import { useUsers } from '@/composables/useUsers'
import Filter from '~/assets/icons/filter.svg'
import DirecDownIcon from '~/assets/icons/direc-down.svg'
import CalendarIcon from '~/assets/icons/calendar.svg'
import QMark from '~/assets/icons/q-mark.svg'
import DotThree from '~/assets/icons/dot-three.svg'


// ---- Reactive State ----
const showModal = ref(false)
const showUserDetails = ref(false)
const name = ref('')
const email = ref('')
const password = ref('')
const isPasswordVisible = ref(false)
const {
  users,
  selectedUser,
  loadingUsers,
  loadingUserDetails,
  usersError,
  userDetailsError,
  fetchUsers,
  fetchUserById,
} = useUsers()

const { updateUserRole, toggleUserStatus } = useAdminUsers()

onMounted(fetchUsers)


// ---- Handlers ----
const togglePasswordVisibility = () => {
  isPasswordVisible.value = !isPasswordVisible.value
}

const openUserDetails = (id) => {
  fetchUserById(id)
  showUserDetails.value = true
}

const closeUserDetails = () => {
  showUserDetails.value = false
}

const goBack = () => {
  showUserDetails.value = false
}

const handleUpdateRole = async (role) => {
  console.log('HANDLE UPDATE ROLE CALLED WITH:', role)
  console.log('SELECTED USER UID:', selectedUser.value?.uid)

  if (!selectedUser.value) return

  try {
    await updateUserRole(selectedUser.value.uid, role)
    selectedUser.value.role = role
    alert('User role updated successfully')
  } catch (err) {
    alert('Failed to update role')
  }
}


</script>

<template>
  <div class="p-24 relative">
    <!-- ===== User Details View ===== -->
    <UserDetails
      v-if="showUserDetails"
      :user="selectedUser"
      :loading="loadingUserDetails"
      :error="userDetailsError"
      @close="closeUserDetails"
      @goBack="goBack"
      @updateRole="handleUpdateRole"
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
            <img :src="Filter" class="w-6 h-6" alt="Filter" />
            <span>Filter</span>
            <img :src="DirecDownIcon" class="w-6 h-6" alt="Down" />
          </button>

          <!-- Date Selector -->
          <button
            class="flex items-center gap-2 px-4 py-2 rounded-lg border border-gray-200 text-black"
          >
            <img :src="CalendarIcon" class="w-6 h-6" alt="Calendar" />
            <span>This Month</span>
            <img :src="DirecDownIcon" class="w-6 h-6" alt="Down" />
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
          <img :src="QMark" class="w-4 h-5" alt="Info" />
        </div>

        <span class="font-semibold">Joined At</span>
        <span class="font-semibold">Total Functions</span>
        <span class="font-semibold">Actions</span>
      </div>

      <!-- Table Rows -->
        <!-- Loading -->
          <div v-if="loadingUsers" class="p-6 text-gray-500 text-center">
            Loading users...
          </div>

          <!-- Error -->
          <div v-else-if="usersError" class="p-6 text-red-500 text-center">
            {{ usersError }}
          </div>

          <!-- Users -->
          <div
            v-else
            v-for="user in users"
            :key="user.uid"
            class="grid grid-cols-5 gap-6 p-4 mb-4 items-center"
          >
            <!-- Username -->
            <div class="flex items-center gap-2">
              <div
                class="w-10 h-10 rounded-full bg-gray-300 flex items-center justify-center"
              >
                <span class="text-white font-semibold">
                  {{ user.name?.[0] || 'U' }}
                </span>
              </div>
              <p class="text-blue-500">
                {{ user.name || user.email || 'Unknown User' }}
              </p>
            </div>

            <!-- Type -->
            <div>
              <span
                class="px-3 py-1 text-xs rounded-full bg-[#B3D8EA] text-[#42489E]"
              >
                {{ user.role || 'User' }}
              </span>
            </div>

            <!-- Joined -->
            <div>
              {{ user.createdAt || '—' }}
            </div>

            <!-- Total Functions -->
            <div>
              {{ user.totalFunctions ?? 0 }}
            </div>

            <!-- Actions -->
            <div class="flex items-center gap-3">
              <!-- Status Toggle -->
              <button
                @click="toggleUserStatus(user)"
                :class="[
                  'px-3 py-1 rounded-full text-xs font-semibold',
                  user.active ? 'bg-green-100 text-green-700' : 'bg-red-100 text-red-700'
                ]"
              >
                {{ user.active ? 'Active' : 'Inactive' }}
              </button>

              <!-- Details -->
              <button @click="openUserDetails(user.id)">
                <img :src="DotThree" class="w-6 h-6" />
              </button>
            </div>


          </div>

          <!-- Empty State -->
          <div
            v-if="!loadingUsers && !users.length"
            class="p-6 text-gray-500 text-center"
          >
            No users found.
          </div>

    </div>
  </div>
</template>

<style scoped>
button {
  cursor: pointer;
}
</style>
