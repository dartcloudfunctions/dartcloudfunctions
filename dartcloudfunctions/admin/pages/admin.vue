<script setup>
/* -----------------------------------------------
   Component Setup
------------------------------------------------ */
defineOptions({ name: 'AdminPage' })

/* -----------------------------------------------
   Imports
------------------------------------------------ */
import { ref, watch } from 'vue'
import DCFNavbar from '../components/shared/DCFNavbar.vue'
import DCFSidebar from '../components/shared/DCFSidebar.vue'
import UsersHome from '../components/admin/UsersHome.vue'
import UsersList from '../components/admin/UsersList.vue'
import UsersInvites from '../components/admin/UsersInvites.vue'
import Settings from '../components/admin/Settings.vue'
import FeatureFlags from '../components/admin/feature-flag/featuredata.vue'

/* -----------------------------------------------
   Reactive State
------------------------------------------------ */
const route = useRoute()
const router = useRouter()

const tabByIndex = {
  1: 'overview',
  2: 'users',
  3: 'invites',
  4: 'settings',
  5: 'feature-flags',
}

const indexByTab = {
  overview: 1,
  users: 2,
  invites: 3,
  settings: 4,
  'feature-flags': 5,
}

const getTabIndex = (tab) => {
  const normalizedTab = Array.isArray(tab) ? tab[0] : tab
  return indexByTab[normalizedTab] || 1
}

const activeButton = ref(getTabIndex(route.query.tab))

watch(
  () => route.query.tab,
  (tab) => {
    activeButton.value = getTabIndex(tab)
  },
)

/* -----------------------------------------------
   Methods
------------------------------------------------ */
const setActive = (index) => {
  activeButton.value = index
  router.replace({
    path: '/admin',
    query: {
      ...route.query,
      tab: tabByIndex[index] || tabByIndex[1],
    },
  })
}
</script>

<template>
  <div class="flex">
    <!-- ===== Sidebar ===== -->
    <DCFSidebar :activeButton="activeButton" :setActive="setActive" />

    <!-- ===== Main Content ===== -->
    <div class="flex-1 ml-40 mx-auto max-w-[1300px]">
      <!-- Navbar -->
      <DCFNavbar />

      <!-- Dynamic Views -->
      <UsersHome v-if="activeButton === 1" />
      <UsersList v-if="activeButton === 2" />
      <UsersInvites v-if="activeButton === 3" />
      <Settings v-if="activeButton === 4" />
      <FeatureFlags v-if="activeButton === 5" />
    </div>
  </div>
</template>

<style scoped>
/* Page-level layout tuning */
</style>
