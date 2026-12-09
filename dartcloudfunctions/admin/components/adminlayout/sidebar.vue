<template>
  <aside class="w-64 h-screen bg-white border-r px-4 py-6 mt-4">
    <div class="text-xs text-gray-400 uppercase mb-3">
      Main Menu
    </div>

    <nav class="space-y-2">
      <NuxtLink
        to="/dashboard"
        :class="linkClass('/dashboard')"
      >
        <img src="/assets/images/dashboard.png" alt="" class="w-auto" />
        <span>Dashboard</span>
      </NuxtLink>

      <NuxtLink
        v-if="canManageAdminArea"
        to="/dashboard/feature-flags"
        :class="linkClass('/dashboard/feature-flags')"
      >
        <img src="/assets/images/flag.png" alt="" class="w-auto" />
        <span>Feature Flags</span>
      </NuxtLink>

      <NuxtLink
        v-if="canManageAdminArea"
        to="/dashboard/user-management"
        :class="linkClass('/dashboard/user-management')"
      >
        <img src="/assets/images/envir.png" alt="" class="w-auto" />
        <span>User Management</span>
      </NuxtLink>

      <NuxtLink
        v-if="canManageAdminArea"
        to="/dashboard/user-role"
        :class="linkClass('/dashboard/user-role')"
      >
        <img src="/assets/images/envir.png" alt="" class="w-auto" />
        <span>Users & Roles</span>
      </NuxtLink>
    </nav>

    <div class="my-5 border-t border-gray-200"></div>

    <div class="text-xs text-gray-500 uppercase mb-3">
      Preferences
    </div>

    <nav class="space-y-2">
      <NuxtLink
        v-if="canManageAdminArea"
        to="/dashboard/setting"
        :class="linkClass('/dashboard/setting')"
      >
        <img src="/assets/images/setting.png" alt="" class="w-auto" />
        <span>Settings</span>
      </NuxtLink>

      <div class="px-4 py-4">
        <button
          @click="handleLogout"
          class="flex items-center space-x-2 text-gray-500 hover:text-red-600 transition w-full"
        >
          <img src="/assets/images/support.png" alt="Logout" class="w-5 h-5" />
          <span>Log Out</span>
        </button>
      </div>
    </nav>
  </aside>
</template>

<script setup lang="ts">
import { signOut } from 'firebase/auth'
import { useToast } from 'vue-toastification'

const { $api, $firebaseAuth } = useNuxtApp()
const { session, clearSession, hydrateSession } = useAdminSession()
const router = useRouter()
const route = useRoute()
const toast = useToast()

if (import.meta.client) {
  hydrateSession()
}

const canManageAdminArea = computed(() => {
  const role = session.value?.user?.role
  return role === 'admin' || role === 'super_user'
})

const linkClass = (targetPath: string) => [
  'flex items-center space-x-3 px-2 py-2 transition',
  route.path === targetPath
    ? 'bg-[#E5E5E5] rounded-[30px] text-black'
    : 'text-gray-700 hover:text-black hover:bg-gray-100 rounded-md',
]

const handleLogout = async () => {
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
</script>
