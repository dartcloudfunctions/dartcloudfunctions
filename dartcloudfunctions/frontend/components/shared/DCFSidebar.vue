<script setup>
import { useRouter } from 'vue-router'
import { ref, computed } from 'vue'

import UsersIcon from '~/assets/icons/ic_twotone-people.svg'
import { logout } from '~/services/auth.js'

const router = useRouter()

const props = defineProps({
  setActive: Function,
  activeButton: Number,
  plan: String, // 'sandbox' | 'standard' | 'enterprise'
  suiteMode: { type: Boolean, default: false },
})

const showTeamsTab = computed(() => {
  return ['enterprise', 'enhance'].includes(props.plan)
})

const showLogoutModal = ref(false)

const functionTabIndex = computed(() => (props.plan === 'sandbox' ? 2 : 3))

const goToTeams = () => {
  props.setActive(5)
}


const navigateToLogin = async () => {
  localStorage.removeItem('enterprise_signed_up')
  localStorage.removeItem('sandbox_started')
  localStorage.removeItem('login_locked')
  await logout().catch(() => { })
  router.push('/login')
}

const confirmLogout = async () => {
  showLogoutModal.value = false

  localStorage.removeItem('enterprise_signed_up')
  localStorage.removeItem('sandbox_started')
  localStorage.removeItem('login_locked')

  await logout().catch(() => { })
  router.push('/login')
}

const cancelLogout = () => {
  showLogoutModal.value = false
}
</script>

<template>
  <aside data-tour="sidebar-nav"
    class="hidden fixed md:grid h-screen w-28 bg-white border-r border-gray-200 pt-20 px-4 py-6 grid-rows-[1fr_auto]">
    <nav class="flex flex-col space-y-2">

      <!-- Dashboard -->
      <button v-if="!suiteMode" data-tour="sidebar-dashboard" data-testid="sidebar-dashboard" @click="setActive(1)"
        class="relative flex items-center justify-center w-full h-14 rounded-lg cursor-pointer">
        <div :class="[
          'w-10 h-10 flex items-center justify-center rounded-xl',
          activeButton === 1 ? 'bg-blue-100 text-blue-600' : ''
        ]">
          <img src="/icons/Dashboard.svg" class="w-6 h-6" />
        </div>
      </button>

      <!-- Stack (Functions for Sandbox) -->
      <button v-if="!suiteMode" :data-tour="functionTabIndex === 2 ? 'sidebar-functions' : null"
        :data-testid="functionTabIndex === 2 ? 'sidebar-functions' : 'sidebar-integrations'" @click="setActive(2)"
        class="relative flex items-center justify-center w-full h-14 rounded-lg cursor-pointer">
        <div :class="[
          'w-10 h-10 flex items-center justify-center rounded-xl',
          activeButton === 2 ? 'bg-blue-100 text-blue-600' : ''
        ]">
          <img src="/icons/stack.svg" class="w-6 h-6" />
        </div>
      </button>

      <!-- Wallet (Functions for Standard & Enterprise) -->
      <button :data-tour="functionTabIndex === 3 ? 'sidebar-functions' : null"
        aria-label="Functions" title="Functions"
        :data-testid="functionTabIndex === 3 ? 'sidebar-functions' : 'sidebar-wallet'" @click="setActive(3)"
        class="relative flex items-center justify-center w-full h-14 rounded-lg cursor-pointer">
        <div :class="[
          'w-10 h-10 flex items-center justify-center rounded-xl',
          activeButton === 3 ? 'bg-blue-100 text-blue-600' : ''
        ]">
          <img src="/icons/wallet-2.svg" class="w-6 h-6" />
        </div>
      </button>

      <!-- Teams (NEW) -->
      <button v-if="showTeamsTab" data-testid="sidebar-teams" @click="goToTeams"
        class="relative flex items-center justify-center w-full h-14 rounded-lg cursor-pointer">
        <div :class="[
          'w-10 h-10 flex items-center justify-center rounded-xl',
          activeButton === 5 ? 'bg-blue-100' : ''
        ]">
          <img :src="UsersIcon" class="w-6 h-6" />
        </div>
      </button>


      <!-- Settings -->
      <a v-if="suiteMode" href="https://console.aortem.io/" aria-label="Applications and plan" title="Applications and plan" class="flex h-14 items-center justify-center rounded-lg hover:bg-blue-50">
        <img src="/icons/setting.svg" alt="" class="h-6 w-6" />
      </a>
      <a v-if="suiteMode" href="https://docs.dartcloudfunctions.com/" aria-label="Documentation" title="Documentation" class="flex h-14 items-center justify-center rounded-lg hover:bg-blue-50">
        <img src="/icons/stack.svg" alt="" class="h-6 w-6" />
      </a>
      <a v-if="suiteMode" href="https://app.aortem.io/support" aria-label="Customer support" title="Customer support" class="flex h-14 items-center justify-center rounded-lg hover:bg-blue-50">
        <span class="text-xl font-semibold text-[#42389E]">?</span>
      </a>
      <button v-else data-tour="sidebar-settings" data-testid="sidebar-settings" @click="setActive(4)"
        class="relative flex items-center justify-center w-full h-14 rounded-lg cursor-pointer">
        <div :class="[
          'w-10 h-10 flex items-center justify-center rounded-xl',
          activeButton === 4 ? 'bg-blue-100 text-blue-600' : ''
        ]">
          <img src="/icons/setting.svg" class="w-6 h-6" />
        </div>
      </button>
    </nav>


  </aside>

  <!-- Logout Confirmation Modal -->
  <div v-if="showLogoutModal" class="fixed inset-0 flex items-center justify-center bg-black bg-opacity-40 z-50">
    <div class="bg-white rounded-2xl p-6 w-80 shadow-lg">
      <h2 class="text-lg font-semibold text-gray-800 mb-2">
        Confirm Logout
      </h2>
      <p class="text-sm text-gray-500 mb-6">
        Are you sure you want to logout?
      </p>

      <div class="flex justify-end space-x-3">
        <!-- No -->
        <button @click="cancelLogout"
          class="px-4 py-2 rounded-lg border border-gray-300 text-gray-600 hover:bg-gray-100">
          No
        </button>

        <!-- Yes -->
        <button @click="confirmLogout" class="px-4 py-2 rounded-lg bg-red-500 text-white hover:bg-red-600">
          Yes, Logout
        </button>
      </div>
    </div>
  </div>
</template>
