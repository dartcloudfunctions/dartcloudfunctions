<script setup>
defineOptions({ name: 'StandardPage' });
import { ref, onMounted } from 'vue'

import DCFNavbar from '../components/shared/DCFNavbar.vue'
import DCFSidebar from '../components/shared/DCFSidebar.vue'
import EntHome from '../components/enterprise/EntHome.vue'
import EntIntegrations from '../components/enterprise/EntIntegrations.vue'
import EntSettings from '../components/enterprise/EntSettings.vue'

import EntFuctiontable from '~/components/enterprise/EntFuctiontable.vue';
import DashboardTour from '@/components/tour/DashboardTour.vue'
import FunctionWorkspace from '~/components/suite/FunctionWorkspace.vue'
import { suiteUuid } from '~/utils/suiteWorkspace'

const route = useRoute()
const { $suiteFunctions: suite } = useNuxtApp()
const suiteMode = typeof route.query.organization === 'string' && suiteUuid.test(route.query.organization)
const suiteContext = suite.context
const functionWorkspace = ref(null)
async function suiteLogout() {
  if (await functionWorkspace.value?.logout()) {
    await navigateTo({ path: '/suite', query: { organization: route.query.organization } })
  }
}

// Sidebar state
const activeButton = ref(suiteMode ? 3 : 1)
const org = ref('')
const setActive = (buttonIndex) => (activeButton.value = buttonIndex)

onMounted(() => {
  if (suiteMode) return
  if (import.meta.client) {
    org.value =
      localStorage.getItem('current_organization') ||
      localStorage.getItem('organization_name') ||
      ''
  }

  window.__goToFunctionsTab = () => {
    // Standard & Enterprise: Functions is always tab 3
    setActive(3)
  }
})

</script>

<template>
  <div class="flex">
    <DCFSidebar :setActive="setActive" :activeButton="activeButton" plan="standard" :suite-mode="suiteMode" />

    <div class="min-w-0 flex-1 mx-auto max-w-[1300px]" :class="suiteMode ? 'md:ml-28' : 'ml-40'">
      <DCFNavbar :suite-mode="suiteMode" :suite-workspace="suiteContext" @suite-sign-out="suiteLogout" />

      <!-- Enterprise dashboard -->
      <div class="p-6" :class="suiteMode ? 'pt-24' : ''">
        <FunctionWorkspace v-if="suiteMode" ref="functionWorkspace" />
        <EntHome v-else-if="activeButton === 1" />
        <EntIntegrations v-else-if="activeButton === 2" :organization="org" />

        <EntFuctiontable v-else-if="activeButton === 3" />
        <EntSettings v-else-if="activeButton === 4" />
      </div>
    </div>
  </div>
  <DashboardTour v-if="!suiteMode" />
</template>
