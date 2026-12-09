<script setup>
// imports
import { useRouter } from 'vue-router'
import Dashboard from '@/assets/icons/dashboard.svg'
import Stack from '~/assets/icons/stack.svg'
import Wallet from '~/assets/icons/wallet-2.svg'
import Settings from '~/assets/icons/settings-cog.svg'
import Content from '~/assets/icons/Content.png'
import Headphones from '~/assets/icons/headphones.svg'
import Login from '~/assets/icons/login.svg'

const router = useRouter()

// Props for active button and navigation function

defineProps({
  setActive: Function,
  activeButton: Number,
})

const navigateToLogin = () => {
  // Clear all session flags
  globalThis.localStorage.removeItem('enterprise_signed_up')
  globalThis.localStorage.removeItem('sandbox_started')
  globalThis.localStorage.removeItem('login_locked')

  // Redirect to login
  router.push('/login')
}
</script>

<template>
  <aside
    class="hidden fixed md:grid h-screen w-28 bg-white border-r border-gray-200 pt-20 px-4 py-6 grid-rows-[1fr_auto] outline-0"
  >

    <!-- 🔝 Sidebar Navigation -->
    <nav class="flex flex-col space-y-2 min-h-0 overflow-y-auto pr-1">

      <!-- Dashboard -->
      <button
        @click="setActive(1)"
        class="relative flex items-center justify-center w-full h-14 rounded-lg cursor-pointer text-gray-400"
      >
        <div
          :class="[
            'w-10 h-10 flex items-center justify-center rounded-xl',
            activeButton === 1 ? 'bg-blue-100 text-blue-600' : ''
          ]"
        >
          <img :src="Dashboard" alt="Dashboard" class="w-6 h-6" />
        </div>
      </button>

      <!-- Stack -->
      <button
        @click="setActive(2)"
        class="relative flex items-center justify-center w-full h-14 rounded-lg cursor-pointer text-gray-400"
      >
        <div
          :class="[
            'w-10 h-10 flex items-center justify-center rounded-xl',
            activeButton === 2 ? 'bg-blue-100 text-blue-600' : ''
          ]"
        >
          <img :src="Stack" alt="Stack" class="w-6 h-6" />
        </div>
      </button>

      <!-- Wallet -->
      <button
        @click="setActive(3)"
        class="relative flex items-center justify-center w-full h-14 rounded-lg cursor-pointer text-gray-400"
      >
        <div
          :class="[
            'w-10 h-10 flex items-center justify-center rounded-xl',
            activeButton === 3 ? 'bg-blue-100 text-blue-600' : ''
          ]"
        >
          <img :src="Wallet" alt="Functions" class="w-6 h-6" />
        </div>
      </button>

      <!-- Settings -->
      <button
        @click="setActive(4)"
        class="relative flex items-center justify-center w-full h-14 rounded-lg cursor-pointer text-gray-400"
      >
        <div
          :class="[
            'w-10 h-10 flex items-center justify-center rounded-xl',
            activeButton === 4 ? 'bg-blue-100 text-blue-600' : ''
          ]"
        >
          <img :src="Settings" alt="Settings" class="w-6 h-6" />
        </div>
      </button>

      <!-- Feature Flags -->
      <button
        @click="setActive(5)"
        class="relative flex items-center justify-center w-full h-14 rounded-lg cursor-pointer text-gray-400"
      >
        <div
          :class="[
            'w-10 h-10 flex items-center justify-center rounded-xl',
            activeButton === 5 ? 'bg-blue-100 text-blue-600' : ''
          ]"
        >
          <img :src="Content" alt="Feature flags" class="w-6 h-6" />
        </div>
      </button>
    </nav>

    <!-- 🔚 Bottom Actions -->
    <div class="mt-4 space-y-2">

      <!-- Help -->
      <button
        @click="navigateToLogin"
        class="relative flex items-center justify-center w-full h-14 rounded-lg cursor-pointer text-gray-400"
      >
        <div
          :class="[
            'w-10 h-10 flex items-center justify-center rounded-xl',
            activeButton === 6 ? 'bg-blue-100 text-blue-600' : ''
          ]"
        >
          <img :src="Headphones" alt="Help" class="w-6 h-6" />
        </div>
      </button>

      <!-- Logout -->
      <button
        @click="navigateToLogin"
        class="relative flex items-center justify-center w-full h-14 rounded-lg cursor-pointer text-gray-400"
      >
        <div
          :class="[
            'w-10 h-10 flex items-center justify-center rounded-xl',
            activeButton === 7 ? 'bg-blue-100 text-blue-600' : ''
          ]"
        >
          <img :src="Login" alt="Logout" class="w-6 h-6" />
        </div>
      </button>
    </div>
  </aside>
</template>
