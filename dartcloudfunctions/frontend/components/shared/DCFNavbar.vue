<script setup>
import { computed, ref, watch, onMounted, onBeforeUnmount } from 'vue'
import { useRouter } from 'vue-router'
import { toast } from 'vue3-toastify'
import { getAuth, onAuthStateChanged } from 'firebase/auth'
import { useUserProfile } from '../../composables/useUserProfile'
import { fetchAvatarObjectUrl, uploadAvatarFile } from '../../utils/avatar'
import { useApiBaseUrl } from '~/composables/useApiBaseUrl'
import { useTenant } from '~/composables/useTenant'
import IconDocumentation from '~/components/icons/IconDocumentation.vue'
import { openDcfDocumentation } from '~/utils/documentation'
import { logout } from '~/services/auth.js'

const props = defineProps({
  disable: { type: Boolean, default: false },
  suiteMode: { type: Boolean, default: false },
  suiteWorkspace: { type: Object, default: null },
})
const emit = defineEmits(['suite-sign-out'])

const API_BASE_URL = `${useApiBaseUrl()}/api`
const AVATAR_ENDPOINT = `${API_BASE_URL}/v1/me/avatar`

// --- State ---
const isInteractive = ref(!props.disable)
const user = ref(null)
const userEmail = ref('user@example.com')
const userName = ref('User Name')
const userToken = ref(null)
const notificationMenuOpen = ref(false)
const notificationsLoading = ref(false)
const notifications = ref([])
const unreadCount = ref(0)
const notificationMenuRef = ref(null)
const profileMenuOpen = ref(false)
const profileMenuRef = ref(null)
const router = useRouter()
const selectedTenantId = ref('')

// --- Shared Avatar State ---
const { globalAvatarUrl, setGlobalAvatar } = useUserProfile()
const {
  tenant,
  tenantMemberships,
  fetchTenant,
  fetchTenantMemberships,
  hydrateTenantFromStorage,
  hydrateTenantMembershipsFromStorage,
  selectTenant,
} = useTenant()
const isUploading = ref(false)
const fileInputRef = ref(null)

const workspaceOptions = computed(() =>
  tenantMemberships.value.filter(workspace => workspace?.id),
)
const shouldShowWorkspaceSwitcher = computed(() => workspaceOptions.value.length > 1)

watch(
  () => props.disable,
  (val) => {
    isInteractive.value = !val
  },
)

// 1. Load Avatar (GET)
const loadAvatar = async (token) => {
  if (!token) return

  // If we already have the avatar from Settings or previous load, don't refetch
  if (globalAvatarUrl.value) return

  try {
    const avatarUrl = await fetchAvatarObjectUrl(AVATAR_ENDPOINT, token)
    setGlobalAvatar(avatarUrl)
  } catch (e) {
    globalThis.console.error('Failed to load avatar:', e)
  }
}

const loadTenantContext = async () => {
  hydrateTenantFromStorage()
  hydrateTenantMembershipsFromStorage()
  selectedTenantId.value = tenant.value?.id || globalThis.localStorage.getItem('activeTenantId') || ''

  await Promise.all([
    fetchTenant({ force: true }),
    fetchTenantMemberships({ force: true }),
  ])

  selectedTenantId.value = tenant.value?.id || globalThis.localStorage.getItem('activeTenantId') || ''
}

// 2. Upload Avatar (Header Logic)
const handleFileUpload = async (e) => {
  const file = e.target.files?.[0]
  if (!file || !userToken.value) return

  if (file.size > 5 * 1024 * 1024) {
    toast.error('File too large (Max 5MB)')
    return
  }

  isUploading.value = true

  try {
    await uploadAvatarFile(AVATAR_ENDPOINT, userToken.value, file)
    const avatarUrl = await fetchAvatarObjectUrl(AVATAR_ENDPOINT, userToken.value)

    toast.success('Avatar updated successfully')
    setGlobalAvatar(avatarUrl)
  } catch (err) {
    globalThis.console.error(err)
    toast.error(`Upload failed: ${err.message}`)
  } finally {
    isUploading.value = false
    if (fileInputRef.value) fileInputRef.value.value = ''
  }
}

onMounted(() => {
  if (props.suiteMode) return
  const auth = getAuth()
  onAuthStateChanged(auth, async (currentUser) => {
    if (currentUser) {
      user.value = currentUser
      userEmail.value = currentUser.email
      userName.value = currentUser.displayName || 'User'

      const token = await currentUser.getIdToken()
      userToken.value = token

      loadAvatar(token)
      fetchNotifications()
      loadTenantContext()
    }
  })

  globalThis.document.addEventListener('click', handleDocumentClick)
})

onBeforeUnmount(() => {
  globalThis.document.removeEventListener('click', handleDocumentClick)
})

const fetchNotifications = async () => {
  if (!userToken.value) return

  notificationsLoading.value = true

  try {
    const response = await globalThis.fetch(`${API_BASE_URL}/setting/notification/inbox?limit=8`, {
      headers: {
        Authorization: `Bearer ${userToken.value}`,
        'Content-Type': 'application/json',
      },
    })

    if (!response.ok) {
      throw new Error(`Notification inbox request failed: ${response.status}`)
    }

    const payload = await response.json()
    notifications.value = payload.items || []
    unreadCount.value = payload.unread_count || 0
  } catch (error) {
    globalThis.console.error('Failed to load notification inbox:', error)
  } finally {
    notificationsLoading.value = false
  }
}

const markAllNotificationsRead = async () => {
  if (!userToken.value || unreadCount.value === 0) return

  try {
    await globalThis.fetch(`${API_BASE_URL}/setting/notification/inbox/read-all`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${userToken.value}`,
        'Content-Type': 'application/json',
      },
    })
    unreadCount.value = 0
    notifications.value = notifications.value.map((item) => ({
      ...item,
      is_read: true,
    }))
  } catch (error) {
    globalThis.console.error('Failed to mark notifications as read:', error)
  }
}

const getNotificationDeepLink = (item) => {
  const link = item?.data?.deep_link || item?.data?.deepLink
  return typeof link === 'string' ? link.trim() : ''
}

const markNotificationRead = async (item) => {
  if (!userToken.value || !item?.id || item.is_read) return

  try {
    await globalThis.fetch(`${API_BASE_URL}/setting/notification/inbox/${item.id}/read`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${userToken.value}`,
        'Content-Type': 'application/json',
      },
    })
    item.is_read = true
    unreadCount.value = Math.max(0, unreadCount.value - 1)
  } catch (error) {
    globalThis.console.error('Failed to mark notification as read:', error)
  }
}

const openNotification = async (item) => {
  const deepLink = getNotificationDeepLink(item)
  if (!deepLink) return

  await markNotificationRead(item)
  notificationMenuOpen.value = false

  if (deepLink.startsWith('/')) {
    await router.push(deepLink)
    return
  }

  try {
    const target = new URL(deepLink, globalThis.location.origin)
    if (target.origin === globalThis.location.origin) {
      await router.push(`${target.pathname}${target.search}${target.hash}`)
      return
    }
  } catch (_) {
    return
  }

  globalThis.location.assign(deepLink)
}

const onAlertClick = async () => {
  if (!isInteractive.value) return
  notificationMenuOpen.value = !notificationMenuOpen.value
  if (notificationMenuOpen.value) {
    await fetchNotifications()
  }
}

const openAvatarUpload = () => {
  if (!isInteractive.value || isUploading.value) return
  profileMenuOpen.value = false
  fileInputRef.value?.click()
}

const toggleProfileMenu = () => {
  if (!isInteractive.value) return
  profileMenuOpen.value = !profileMenuOpen.value
}

const goToPlans = () => {
  profileMenuOpen.value = false
  router.push('/plan')
}

const handleWorkspaceChange = () => {
  const selectedTenant = selectTenant(selectedTenantId.value)
  if (!selectedTenant) return

  notificationMenuOpen.value = false
  profileMenuOpen.value = false
  globalThis.location.reload()
}

const openDocs = () => {
  if (!isInteractive.value) return
  openDcfDocumentation()
}

const handleProfileLogout = async () => {
  profileMenuOpen.value = false
  await logout().catch(() => { })
  router.push('/login')
}

const handleDocumentClick = (event) => {
  if (notificationMenuOpen.value && !notificationMenuRef.value?.contains(event.target)) {
    notificationMenuOpen.value = false
  }

  if (profileMenuOpen.value && !profileMenuRef.value?.contains(event.target)) {
    profileMenuOpen.value = false
  }
}

const formatNotificationTime = (value) => {
  if (!value) return ''

  const date = new Date(value)
  return date.toLocaleString([], {
    month: 'short',
    day: 'numeric',
    hour: 'numeric',
    minute: '2-digit',
  })
}
</script>

<template>
  <nav class="dashboard-navbar fixed top-0 left-0 z-10 w-full bg-[#42389E] shadow-md">
    <div v-if="suiteMode" class="flex min-h-[72px] flex-wrap items-center justify-between gap-4 p-4 text-white">
      <div class="flex min-w-0 items-center gap-5">
        <img src="/icons/DCFlogo.png" alt="DartCloudFunctions" class="h-10 w-40 shrink-0 object-contain" />
        <div class="hidden min-w-0 border-l border-white/30 pl-5 sm:block">
          <p class="text-base font-semibold">Functions</p>
          <p class="text-xs text-indigo-100">Aortem Suite · Standard · $0/month</p>
        </div>
      </div>
      <div class="flex shrink-0 items-center gap-4 text-sm">
        <a href="https://docs.dartcloudfunctions.com/" class="hidden hover:underline sm:block">Documentation</a>
        <button v-if="suiteWorkspace" type="button" class="rounded-lg border border-white/40 px-4 py-2 hover:bg-white/10" @click="emit('suite-sign-out')">Sign out</button>
      </div>
      <div role="navigation" aria-label="Suite navigation" class="flex w-full flex-wrap justify-between gap-3 text-sm md:hidden">
        <a href="https://console.aortem.io/" class="hover:underline">Aortem console</a>
        <a href="https://docs.dartcloudfunctions.com/" class="hover:underline">Documentation</a>
        <a href="https://app.aortem.io/support" class="hover:underline">Support</a>
      </div>
    </div>
    <template v-else>
    <input type="file" ref="fileInputRef" class="hidden" accept="image/jpeg,image/png,image/gif,image/webp"
      @change="handleFileUpload" />

    <div class="hidden md:flex items-center p-4">
      <div class="flex items-center flex-shrink-0">
        <img src="/icons/DCFlogo.png" alt="Logo" class="h-10 w-40 mr-4 object-contain" />
        <div class="px-4 border-l border-gray-400 h-6"></div>
        <span class="text-white font-semibold text-xl">Dashboard</span>
      </div>

      <div class="flex-1"></div>

      <div class="flex items-center space-x-2">
        <label v-if="shouldShowWorkspaceSwitcher" class="sr-only" for="workspace-switcher">
          Workspace
        </label>
        <select v-if="shouldShowWorkspaceSwitcher" id="workspace-switcher" v-model="selectedTenantId"
          class="max-w-56 rounded-md border border-white/30 bg-white px-3 py-2 text-sm font-medium text-slate-900 shadow-sm focus:border-white focus:outline-none focus:ring-2 focus:ring-white/40"
          @change="handleWorkspaceChange">
          <option v-for="workspace in workspaceOptions" :key="workspace.id" :value="workspace.id">
            {{ workspace.name || workspace.id }}
          </option>
        </select>

        <!-- Icons -->
        <div class="px-4 border-l border-gray-400 h-6"></div>
        <button type="button" class="flex-shrink-0 cursor-pointer text-white hover:text-white/80"
          aria-label="Open documentation" title="Documentation" @click="openDocs">
          <IconDocumentation class="mr-4 h-6 w-6" />
        </button>
        <div ref="notificationMenuRef" class="relative">
          <button class="relative flex-shrink-0 cursor-pointer" @click.stop="onAlertClick">
            <img src="/icons/notification.svg" alt="Notifications" class="w-6 h-6" />
            <span v-if="unreadCount > 0"
              class="absolute -right-2 -top-2 min-w-[18px] rounded-full bg-[#F97316] px-1.5 py-0.5 text-center text-[10px] font-bold text-white">
              {{ unreadCount > 9 ? '9+' : unreadCount }}
            </span>
          </button>

          <div v-if="notificationMenuOpen"
            class="absolute right-0 mt-3 w-96 overflow-hidden rounded-2xl border border-slate-200 bg-white shadow-2xl">
            <div class="flex items-center justify-between border-b border-slate-200 px-4 py-3">
              <div>
                <div class="text-sm font-semibold text-slate-900">Notifications</div>
                <div class="text-xs text-slate-500">Sandbox reminders and product updates</div>
              </div>
              <button class="text-xs font-medium text-[#42389E] disabled:opacity-50" :disabled="unreadCount === 0"
                @click.stop="markAllNotificationsRead">
                Mark all read
              </button>
            </div>

            <div v-if="notificationsLoading" class="px-4 py-6 text-sm text-slate-500">
              Loading notifications...
            </div>

            <div v-else-if="notifications.length === 0" class="px-4 py-6 text-sm text-slate-500">
              No notifications yet.
            </div>

            <div v-else class="max-h-96 overflow-y-auto">
              <button v-for="item in notifications" :key="item.id" type="button"
                class="block w-full border-b border-slate-100 px-4 py-3 text-left last:border-b-0"
                :class="[
                  item.is_read ? 'bg-white' : 'bg-orange-50/40',
                  getNotificationDeepLink(item) ? 'cursor-pointer hover:bg-slate-50' : 'cursor-default',
                ]" @click.stop="openNotification(item)">
                <div class="flex items-start justify-between gap-3">
                  <div class="min-w-0">
                    <div class="text-sm font-semibold text-slate-900">{{ item.title }}</div>
                    <div class="mt-1 text-sm text-slate-600">{{ item.message }}</div>
                  </div>
                  <span v-if="!item.is_read"
                    class="mt-1 inline-block h-2.5 w-2.5 flex-shrink-0 rounded-full bg-[#F97316]" />
                </div>
                <div class="mt-2 text-xs text-slate-400">
                  {{ formatNotificationTime(item.created_at) }}
                </div>
              </button>
            </div>
          </div>
        </div>

        <div class="px-4 border-l border-gray-400 h-6"></div>

        <!-- Profile Menu -->
        <div ref="profileMenuRef" class="relative">
          <button type="button"
            class="dashboard-profile flex items-center rounded-md px-2 py-1 text-left transition-colors hover:bg-white/10"
            @click.stop="toggleProfileMenu">
            <div
              class="relative w-10 h-10 rounded-full bg-gray-300 flex items-center justify-center overflow-hidden border-2 border-transparent">
              <div v-if="isUploading" class="absolute inset-0 bg-black/50 flex items-center justify-center z-10">
                <svg class="animate-spin h-4 w-4 text-white" xmlns="http://www.w3.org/2000/svg" fill="none"
                  viewBox="0 0 24 24">
                  <circle class="opacity-25" cx="12" cy="12" r="10" stroke="currentColor" stroke-width="4"></circle>
                  <path class="opacity-75" fill="currentColor"
                    d="M4 12a8 8 0 018-8V0C5.373 0 0 5.373 0 12h4zm2 5.291A7.962 7.962 0 014 12H0c0 3.042 1.135 5.824 3 7.938l3-2.647z">
                  </path>
                </svg>
              </div>

              <img v-if="globalAvatarUrl" :src="globalAvatarUrl" alt="User Avatar" class="w-full h-full object-cover" />
              <span v-else class="text-white font-semibold text-lg">{{
                userName.charAt(0).toUpperCase()
                }}</span>
            </div>

            <div class="px-2 text-white">
              <span class="text-md font-bold block leading-tight">{{ userName }}</span>
              <p class="text-xs opacity-90">{{ userEmail }}</p>
            </div>
            <svg class="ml-1 h-4 w-4 text-white/80" xmlns="http://www.w3.org/2000/svg" fill="none" viewBox="0 0 24 24"
              stroke="currentColor" stroke-width="2">
              <path stroke-linecap="round" stroke-linejoin="round" d="M19 9l-7 7-7-7" />
            </svg>
          </button>

          <div v-if="profileMenuOpen"
            class="absolute right-0 mt-3 w-64 overflow-hidden rounded-md border border-slate-200 bg-white shadow-2xl">
            <div class="border-b border-slate-100 px-4 py-3">
              <div class="truncate text-sm font-semibold text-slate-900">{{ userName }}</div>
              <div class="truncate text-xs text-slate-500">{{ userEmail }}</div>
            </div>
            <button type="button"
              class="flex w-full items-center px-4 py-3 text-left text-sm text-slate-700 hover:bg-slate-50"
              @click="goToPlans">
              Subscription and Plans
            </button>
            <button type="button"
              class="flex w-full items-center px-4 py-3 text-left text-sm text-slate-700 hover:bg-slate-50"
              @click="openAvatarUpload">
              Upload Avatar
            </button>
            <button type="button"
              class="flex w-full items-center px-4 py-3 text-left text-sm font-medium text-red-600 hover:bg-red-50"
              @click="handleProfileLogout">
              Log Out
            </button>
          </div>
        </div>
      </div>
    </div>

    <!-- Mobile Navbar (omitted for brevity, assume logic matches) -->
    </template>
  </nav>
</template>
