<script setup>
import { computed, onBeforeUnmount, onMounted, ref, watch } from 'vue'
import { signOut } from 'firebase/auth'
import { toast } from 'vue3-toastify'
import DCFlogo from '~/assets/icons/DCFlogo.png'
import Notification from '~/assets/icons/notification.svg'
import avatarApi from '@/services/avatarApi'
import { useAdminSettings } from '@/composables/useAdminSettings'

const props = defineProps({
  disable: { type: Boolean, default: false },
  settings: Object,
})

const { settings, fetchUserSettings } = useAdminSettings()
const { $api, $firebaseAuth } = useNuxtApp()
const { session, clearSession, hydrateSession } = useAdminSession()
const router = useRouter()

const adminId = ref(null)
const userName = ref('')
const userEmail = ref('')
const userAvatar = ref(null)
const navbarRef = ref(null)

const mobileMenuOpen = ref(false)
const notificationsOpen = ref(false)
const profileMenuOpen = ref(false)
const isInteractive = ref(!props.disable)
const notificationsLoading = ref(false)
const notificationsError = ref('')
const notificationsFetched = ref(false)
const notificationItems = ref([])
const notificationUnreadCount = ref(0)

const hasNotifications = computed(() => notificationItems.value.length > 0)
const hasUnreadNotifications = computed(() =>
  notificationUnreadCount.value > 0 || notificationItems.value.some((item) => !item.isRead),
)

const displayName = computed(
  () => userName.value || session.value?.user?.displayName || 'Admin user',
)

const displayEmail = computed(
  () => userEmail.value || session.value?.user?.email || '',
)

const profileInitial = computed(() => {
  const source = displayName.value || displayEmail.value || 'U'
  return source.charAt(0).toUpperCase()
})

watch(
  settings,
  (val) => {
    if (!val) return

    userName.value = val.displayName
    userEmail.value = val.email
  },
  { immediate: true },
)

watch(
  () => props.disable,
  (disabled) => {
    isInteractive.value = !disabled
    if (disabled) {
      notificationsOpen.value = false
      profileMenuOpen.value = false
      mobileMenuOpen.value = false
    }
  },
)

const toggleMobileMenu = () => {
  if (!isInteractive.value) return
  mobileMenuOpen.value = !mobileMenuOpen.value
}

const fetchNotifications = async ({ force = false } = {}) => {
  if (!isInteractive.value || notificationsLoading.value) return
  if (notificationsFetched.value && !force) return

  notificationsLoading.value = true
  notificationsError.value = ''

  try {
    const response = await $api('/api/setting/notification/inbox?limit=10')
    const items = Array.isArray(response?.items) ? response.items : []

    notificationItems.value = items.map((item) => ({
      id: item.id,
      title: item.title || 'Notification',
      message: item.message || '',
      isRead: item.is_read === true,
      createdAt: item.created_at,
    }))
    notificationUnreadCount.value = Number(response?.unread_count || 0)
    notificationsFetched.value = true
  } catch (error) {
    console.error('Failed to fetch notifications:', error)
    notificationsError.value = 'Notifications are temporarily unavailable.'
  } finally {
    notificationsLoading.value = false
  }
}

const toggleNotifications = async () => {
  if (!isInteractive.value) return
  notificationsOpen.value = !notificationsOpen.value
  profileMenuOpen.value = false

  if (notificationsOpen.value) {
    await fetchNotifications()
  }
}

const toggleProfileMenu = () => {
  if (!isInteractive.value) return
  profileMenuOpen.value = !profileMenuOpen.value
  notificationsOpen.value = false
}

const goToAccountSettings = () => {
  profileMenuOpen.value = false
  router.push({ path: '/admin', query: { tab: 'settings' } })
}

const handleLogout = async () => {
  profileMenuOpen.value = false

  try {
    await $api('/api/v1/admin/logout', {
      method: 'POST',
    })
  } catch (error) {
    console.error('Logout error:', error)
  } finally {
    await signOut($firebaseAuth).catch(() => undefined)
    clearSession()
    router.push('/auth/login')
    toast.success('You have been logged out successfully.')
  }
}

const fetchAdminSettings = async () => {
  if (!adminId.value) return

  try {
    await fetchUserSettings(adminId.value)
  } catch (err) {
    console.error(err)
  }
}

const fetchAdminAvatar = async () => {
  if (!adminId.value) return

  try {
    const res = await avatarApi.get(
      `/api/v1/admin/settings/${adminId.value}/avatar`,
      { responseType: 'blob' },
    )

    userAvatar.value = URL.createObjectURL(res.data)
  } catch {
    userAvatar.value = null
  }
}

const handleDocumentClick = (event) => {
  if (!navbarRef.value?.contains(event.target)) {
    notificationsOpen.value = false
    profileMenuOpen.value = false
  }
}

onMounted(async () => {
  hydrateSession()
  adminId.value = localStorage.getItem('adminId')
  document.addEventListener('click', handleDocumentClick)

  if (!adminId.value) return

  await Promise.all([
    fetchAdminSettings(),
    fetchAdminAvatar(),
  ])
})

onBeforeUnmount(() => {
  document.removeEventListener('click', handleDocumentClick)
})
</script>

<template>
  <nav ref="navbarRef" class="fixed top-0 left-0 z-10 w-full bg-[#42389E] shadow-md">
    <div class="hidden md:flex items-center p-4">
      <div class="flex items-center flex-shrink-0">
        <img :src="DCFlogo" alt="Logo" class="h-10 w-40 mr-4 object-contain" />
        <div class="px-4 border-l border-gray-400 h-6"></div>
        <span class="text-white font-semibold text-xl">Dashboard</span>
      </div>

      <div class="flex-1"></div>

      <div class="flex items-center space-x-2">
        <div class="px-4 border-l border-gray-400 h-6"></div>

        <div class="relative">
          <button
            class="flex-shrink-0 cursor-pointer transition-opacity"
            :class="{ 'pointer-events-none opacity-50': !isInteractive }"
            type="button"
            aria-label="Notifications"
            :aria-expanded="notificationsOpen"
            @click.stop="toggleNotifications"
          >
            <img :src="Notification" alt="Notifications" class="w-6 h-6" />
            <span
              v-if="hasUnreadNotifications"
              class="absolute -right-1 -top-1 h-2.5 w-2.5 rounded-full bg-red-500 ring-2 ring-[#42389E]"
            ></span>
          </button>

          <div
            v-if="notificationsOpen"
            class="absolute right-0 mt-4 w-80 rounded-lg border border-gray-200 bg-white py-3 text-gray-900 shadow-xl"
          >
            <div class="border-b border-gray-100 px-4 pb-3">
              <p class="text-sm font-semibold">Notifications</p>
            </div>

            <div v-if="notificationsLoading" class="px-4 py-6 text-center">
              <p class="text-sm font-medium text-gray-900">Loading notifications...</p>
            </div>

            <div v-else-if="notificationsError" class="px-4 py-6 text-center">
              <p class="text-sm font-medium text-gray-900">Unable to load notifications</p>
              <p class="mt-1 text-xs text-gray-500">{{ notificationsError }}</p>
              <button
                class="mt-3 rounded-md bg-[#42389E] px-3 py-2 text-xs font-semibold text-white"
                type="button"
                @click.stop="fetchNotifications({ force: true })"
              >
                Try again
              </button>
            </div>

            <div v-else-if="hasNotifications" class="max-h-80 overflow-y-auto">
              <button
                v-for="item in notificationItems"
                :key="item.id"
                class="block w-full px-4 py-3 text-left hover:bg-gray-50"
                type="button"
              >
                <p class="text-sm font-medium">{{ item.title }}</p>
                <p class="mt-1 text-xs text-gray-500">{{ item.message }}</p>
              </button>
            </div>

            <div v-else class="px-4 py-6 text-center">
              <p class="text-sm font-medium text-gray-900">No unread notifications</p>
              <p class="mt-1 text-xs text-gray-500">
                Deployment, billing, security, and team updates will appear here.
              </p>
            </div>
          </div>
        </div>

        <div class="px-4 border-l border-gray-400 h-6"></div>

        <div class="relative">
          <button
            class="flex items-center cursor-pointer transition-opacity"
            :class="{ 'pointer-events-none opacity-50': !isInteractive }"
            type="button"
            aria-label="Profile menu"
            :aria-expanded="profileMenuOpen"
            @click.stop="toggleProfileMenu"
          >
            <div class="w-10 h-10 rounded-full bg-gray-300 overflow-hidden flex items-center justify-center">
              <img v-if="userAvatar" :src="userAvatar" class="w-full h-full object-cover" alt="Avatar" />
              <span v-else class="text-white font-semibold">
                {{ profileInitial }}
              </span>
            </div>

            <div class="px-2 text-left text-white">
              <span class="block max-w-40 truncate text-md font-bold">{{ displayName }}</span>
              <p class="max-w-48 truncate text-xs opacity-90">{{ displayEmail }}</p>
            </div>
          </button>

          <div
            v-if="profileMenuOpen"
            class="absolute right-0 mt-4 w-72 rounded-lg border border-gray-200 bg-white py-2 text-gray-900 shadow-xl"
          >
            <div class="border-b border-gray-100 px-4 py-3">
              <p class="truncate text-sm font-semibold">{{ displayName }}</p>
              <p class="truncate text-xs text-gray-500">{{ displayEmail }}</p>
            </div>
            <button
              class="block w-full px-4 py-3 text-left text-sm hover:bg-gray-50"
              type="button"
              @click="goToAccountSettings"
            >
              Account settings
            </button>
            <button
              class="block w-full px-4 py-3 text-left text-sm text-red-600 hover:bg-red-50"
              type="button"
              @click="handleLogout"
            >
              Sign out
            </button>
          </div>
        </div>
      </div>
    </div>

    <div class="flex md:hidden items-center justify-between p-4">
      <button
        class="text-white transition-opacity"
        :class="{ 'pointer-events-none opacity-50': !isInteractive }"
        type="button"
        aria-label="Toggle Menu"
        @click="toggleMobileMenu"
      >
        <svg xmlns="http://www.w3.org/2000/svg" class="h-6 w-6" fill="none" stroke="currentColor">
          <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M4 6h16M4 12h16M4 18h16" />
        </svg>
      </button>

      <button
        class="flex-shrink-0 pl-4 transition-opacity"
        :class="{ 'pointer-events-none opacity-50': !isInteractive }"
        type="button"
        aria-label="Notifications"
        @click.stop="toggleNotifications"
      >
        <img :src="Notification" alt="Notifications" class="w-6 h-6" />
      </button>
    </div>

    <transition name="fade">
      <div v-if="notificationsOpen" class="md:hidden bg-white px-4 py-4 text-gray-900 shadow-md">
        <p class="text-sm font-semibold">Notifications</p>
        <p v-if="notificationsLoading" class="mt-3 text-sm text-gray-600">Loading notifications...</p>
        <p v-else-if="notificationsError" class="mt-3 text-sm text-gray-600">{{ notificationsError }}</p>
        <div v-else-if="hasNotifications" class="mt-3 space-y-3">
          <button
            v-for="item in notificationItems"
            :key="item.id"
            class="block w-full text-left"
            type="button"
          >
            <p class="text-sm font-medium">{{ item.title }}</p>
            <p class="mt-1 text-xs text-gray-600">{{ item.message }}</p>
          </button>
        </div>
        <p v-else class="mt-3 text-sm text-gray-600">No unread notifications</p>
      </div>
    </transition>

    <transition name="fade">
      <div v-if="mobileMenuOpen" class="md:hidden bg-[#42489E] p-4 space-y-2">
        <ul>
          <li class="py-2 text-white">Dashboard</li>
          <li class="py-2 text-white">Feature Flags</li>
          <li class="py-2 text-white">Settings</li>
        </ul>
      </div>
    </transition>
  </nav>
</template>

<style scoped>
.fade-enter-active,
.fade-leave-active {
  transition: opacity 0.2s;
}

.fade-enter-from,
.fade-leave-to {
  opacity: 0;
}
</style>
