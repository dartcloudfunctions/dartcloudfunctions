<script setup>
defineOptions({ name: 'enhance' });
import { ref, onMounted } from 'vue'

import DCFNavbar from '../components/shared/DCFNavbar.vue'
import DCFSidebar from '../components/shared/DCFSidebar.vue'
import EntHome from '../components/enterprise/EntHome.vue'
import EntIntegrations from '../components/enterprise/EntIntegrations.vue'
import EntSettings from '../components/enterprise/EntSettings.vue'
import DashboardTour from '@/components/tour/DashboardTour.vue'
import Teams from '@/components/enterprise/Teams.vue'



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

  window.__goToFunctionsTab = () => {
    setActive(3)
  }
})


</script>

<template>
  <div class="flex">
    <DCFSidebar 
      :setActive="setActive" 
      :activeButton="activeButton"
      plan="enhance"
    />


    <div class="flex-1 mx-auto max-w-[1300px] ml-40">
      <DCFNavbar />

      <!-- Enterprise dashboard -->
      <div class="p-6">
        <EntHome v-if="activeButton === 1" />
        <EntIntegrations v-else-if="activeButton === 2" :organization="org" />

        <EntFuctiontable v-else-if="activeButton === 3" />
        <EntSettings v-else-if="activeButton === 4" />
        <Teams v-else-if="activeButton === 5" />
      </div>
    </div>
  </div>
  <DashboardTour />
</template>
