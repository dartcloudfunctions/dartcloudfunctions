<script setup>
defineOptions({ name: 'EnterprisePage' });
import { ref } from 'vue'

import DCFNavbar from '../components/shared/DCFNavbar.vue'
import DCFSidebar from '../components/shared/DCFSidebar.vue'
import EntHome from '../components/enterprise/EntHome.vue'
import EntIntegrations from '../components/enterprise/EntIntegrations.vue'
import EntSettings from '../components/enterprise/EntSettings.vue'
import DashboardTour from '@/components/tour/DashboardTour.vue'
import EntTeams from '../components/enterprise/Teams.vue'
import EnterpriseWrapper from '../components/enterprise/EnterpriseWrapper.vue'


import EntFuctiontable from '~/components/enterprise/EntFuctiontable.vue';

// Sidebar state
const activeButton = ref(1)
const org = ref('')
const setActive = (buttonIndex) => (activeButton.value = buttonIndex)

onMounted(() => {
  if (import.meta.client) {
    org.value =
      localStorage.getItem('current_organization') ||
      localStorage.getItem('organization_name') ||
      ''
  }

  // Used by Shepherd beforeShowPromise
  window.__goToFunctionsTab = () => {
    setActive(3) // Enterprise Functions tab index
  }
})

</script>

<template>
  <div class="flex">
    <DCFSidebar :setActive="setActive" :activeButton="activeButton" plan="enterprise" />


    <div class="flex-1 mx-auto max-w-[1300px] ml-40">
      <DCFNavbar />

      <!-- Enterprise dashboard -->
      <div class="p-6">
      <EnterpriseWrapper>
        <template v-if="activeButton === 1">
          <EntHome />
        </template>

        <template v-else-if="activeButton === 2">
          <EntIntegrations :organization="org" />
        </template>

        <template v-else-if="activeButton === 3">
          <EntFuctiontable />
        </template>

        <template v-else-if="activeButton === 4">
          <EntSettings />
        </template>

        <template v-else-if="activeButton === 5">
          <EntTeams />
        </template>
      </EnterpriseWrapper>
    </div>
    </div>
  </div>
  <DashboardTour />
</template>
