<script setup>
/* =======================================================
   🧩 Component Definition
======================================================= */
defineOptions({ name: 'SandboxPage' })

/* =======================================================
   📦 Imports
======================================================= */
import { ref, onMounted } from 'vue'
import DCFNavbar from '../components/shared/DCFNavbar.vue'
import DCFSidebar from '../components/shared/DCFSidebar.vue'
import EntryPlan from './plan.vue'
import SandHome from '../components/sandbox/SandHome.vue'
import SandFuncs from '@/components/sandbox/SandFuncs.vue'
import SandPlan from '@/components/sandbox/SandPlan.vue'
import SandboxSettings from '@/components/sandbox/SandboxSettings.vue'
import DashboardTour from '@/components/tour/DashboardTour.vue'

/* =======================================================
   📊 State Management
======================================================= */
const hasStarted = ref(false)
const activeButton = ref(1)

/* =======================================================
   🚀 Lifecycle Hook
======================================================= */
onMounted(() => {
  hasStarted.value = globalThis.localStorage.getItem('sandbox_started') === 'true'
})

/* =======================================================
   ⚙️ Methods
======================================================= */
const setActive = (buttonIndex) => {
  activeButton.value = buttonIndex
}
window.__goToFunctionsTab = () => {
  setActive(2)
}


const startSandbox = () => {
  globalThis.localStorage.setItem('sandbox_started', 'true')
  hasStarted.value = true
}
</script>

<template>
  <div>
    <!-- 🧭 Initial Entry View -->
    <EntryPlan v-if="!hasStarted" @start="startSandbox" />

    <!-- 🧪 Sandbox Main View -->
    <div v-else class="flex">
      <!-- 🔹 Sidebar -->
      <DCFSidebar
        :plan="'sandbox'"
        :setActive="setActive"
        :activeButton="activeButton"
      />

      <div class="ml-64 flex-1">
        <!-- 🔹 Navbar -->
        <DCFNavbar />

        <!-- 🔹 Main Sections -->
        <SandHome v-if="activeButton === 1" />
        <SandFuncs v-else-if="activeButton === 2" />
        <SandPlan v-if="activeButton === 3" />
        <SandboxSettings  v-else-if="activeButton === 4" />
      </div>
    </div>
  </div>
  <DashboardTour />
</template>

<style scoped>
/* 🎨 Optional: Page-specific layout styles */
</style>
