<script setup>
import { ref, shallowRef, onMounted } from 'vue'
import StanSchedules from './StanSchedules.vue'
import StanLogs from './StanLogs.vue'
import StanEditFunc from './StanEditFunc.vue'
import EntSettingsPlan from '../shared/SettingsPlan.vue'
import ProjectCreate from '../shared/projectCreate.vue'

const activeComponent = shallowRef(null)

const openUpgradePlan = () => {
  activeComponent.value = EntSettingsPlan
}

const showProjectModal = ref(false)

const openProjectModal = () => {
  showProjectModal.value = true
}

const closeProjectModal = () => {
  showProjectModal.value = false
}


const showDropdown = ref(null)
const menuOptions = [
  { label: 'Schedules', action: 'Schedules' },
  { label: 'Logs', action: 'Logs' },
  { label: 'Redeploy function', action: 'Redeploy' },
  { label: 'Undeploy function', action: 'Undeploy' },
  { label: 'View function', action: 'View' },
]

const toggleDropdown = (index) => {
  showDropdown.value = showDropdown.value === index ? null : index
}

const selectAction = (action) => {
  if (action === 'Schedules') activeComponent.value = StanSchedules
  else if (action === 'Logs') activeComponent.value = StanLogs
  else if (action === 'View') activeComponent.value = StanEditFunc
  showDropdown.value = null
}


onMounted(() => {
  const hasProject = localStorage.getItem('project_created')
  showProjectModal.value = !hasProject
})

</script>
<template>
  <div class="bg-white p-12 rounded-lg min-w-[320px] max-w-full">
    <div v-if="!activeComponent">
      <div class="pb-24"></div>
      <div class="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-2 gap-4">
        <h1 class="pb-8 text-3xl font-bold">Hello User 👋</h1>

        <!-- Right-aligned New Project Pill Dropdown -->
        <div class="flex justify-end pb-4">
          <div class="relative">
            <!-- Pill dropdown trigger -->
            <button @click="toggleDropdown('newProject')"
              class="w-64 h-12 text-left bg-white border border-gray-300 rounded-full px-6 py-3 shadow-sm flex justify-between items-center">
              <span>New Aortem Project</span>
              <img src="/icons/direc-down.svg" alt="Down" class="w-5 h-5 transform transition-transform"
                :class="{ 'rotate-180': showDropdown === 'newProject' }" />
            </button>

            <!-- Dropdown card -->
            <div v-if="showDropdown === 'newProject'"
              class="absolute top-full right-0 mt-2 w-full bg-white border rounded-xl shadow-lg p-4 z-10">
              <div class="text-lg font-semibold mb-4">New Aortem Project</div>
              <button class="w-full py-2 bg-[#42489E] text-white font-medium rounded-md hover:opacity-90 transition"
                @click="openProjectModal" :disabled="projectExists">
                Create new project
              </button>
              <div v-if="projectExists" class="text-xs text-gray-500 mt-2">
                You can only create one project.
              </div>
            </div>
          </div>
        </div>
      </div>

      <!-- Modal overlay -->
      <div v-if="showProjectModal" class="fixed inset-0 z-50 flex items-center justify-center bg-opacity-10">
        <!-- Modal content -->
        <div class="relative bg-white rounded-lg shadow-lg p-6 w-full max-w-lg">
          <!-- Close button -->
          <button @click="closeProjectModal" class="absolute top-3 right-3 text-gray-400 hover:text-gray-600">
            ✕
          </button>

          <!-- Actual Project component -->
          <ProjectCreate v-if="showProjectModal" :plan="'standard'" @close="closeProjectModal" @get-started="handleGetStarted" />
        </div>
      </div>


      <div class="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-4">
        <!-- Card 1: Total Functions -->
        <div class="p-8 border rounded-xl shadow-sm bg-white border-gray-200">
          <div class="flex items-center justify-start">
            <span class="inline-block w-3 h-3 rounded-full bg-blue-500"></span>
            <div class="pr-2"></div>

            <div class="text-lg font-medium mb-3">Total Functions</div>
          </div>
          <div class="pt-2 pb-2 text-2xl font-bold">1</div>
          <div class="text-gray-600">Functions</div>
          <div class="w-full h-4 rounded-full bg-gray-200 mb-2">
            <div class="h-4 rounded-full bg-blue-500 w-full"></div>
          </div>
          <div class="flex justify-between text-xs text-gray-600 font-medium">
            <span>1/1</span>

            <span>Max</span>
          </div>
        </div>

        <!-- Card 2: Deployable Functions -->
        <div class="p-8 border rounded-xl shadow-sm bg-white border-gray-200">
          <div class="flex items-center justify-start">
            <span class="inline-block w-3 h-3 rounded-full bg-green-500"></span>
            <div class="pr-2"></div>

            <div class="text-lg font-medium 0 mb-3">Deployable Functions</div>
          </div>
          <div class="pt-2 pb-2 text-2xl font-bold">1</div>
          <div class="text-gray-600">Deployed</div>
          <div class="w-full h-4 rounded-full bg-gray-200 mb-2">
            <div class="h-4 rounded-full bg-green-500 w-full"></div>
            <div class="pr-2"></div>
          </div>
          <div class="flex justify-between text-xs text-gray-600 font-medium">
            <span>1/1</span>

            <span>Max</span>
          </div>
        </div>

        <!-- Card 3: Total Invocations -->
        <div class="p-8 border rounded-xl shadow-sm bg-white border-gray-200">
          <div class="flex items-center justify-start">
            <span class="inline-block w-3 h-3 rounded-full bg-yellow-500"></span>
            <div class="pr-2"></div>

            <div class="text-lg font-medium mb-3">Total Invocations</div>
          </div>
          <div class="pt-2 pb-2 text-2xl font-bold">1</div>
          <div class="text-gray-600">Invocations</div>
          <div class="w-full h-4 rounded-full bg-gray-200 mb-2">
            <div class="h-4 rounded-full bg-yellow-500 w-full"></div>
          </div>
          <div class="flex justify-between text-xs text-gray-600 font-medium">
            <span>1/1</span>

            <span>Max</span>
          </div>
        </div>

        <!-- Card 4: Total Alerts -->
        <div class="p-8 border rounded-xl shadow-sm bg-white border-gray-200">
          <div class="flex items-center justify-start">
            <span class="inline-block w-3 h-3 rounded-full bg-red-500"></span>
            <div class="pr-2"></div>
            <div class="text-lg font-medium mb-3">Total Alerts</div>
          </div>
          <div class="pt-2 pb-2 text-2xl font-bold">1</div>
          <div class="text-gray-600">Alerts</div>
          <div class="w-full h-4 rounded-full bg-gray-200 mb-2">
            <div class="h-4 rounded-full bg-red-500 w-full"></div>
          </div>
          <div class="flex justify-between text-xs text-gray-600 font-medium">
            <span>1/1</span>

            <span>Max</span>
          </div>
        </div>
      </div>

      <div class="pt-4"></div>

      <div class="mt-6 bg-white p-4 rounded-sm outline-1 outline-gray-200">
        <div class="flex justify-between items-center mb-4">
          <h1 class="text-lg">List of Functions</h1>
          <div class="flex items-center gap-4">
            <button class="flex items-center px-4 py-2 text-black bg-white rounded-sm outline-1 outline-gray-200 gap-2">
              <img src="/icons/filter.svg" alt="Filter" class="w-6 h-6" />
              <span class="text-sm sm:text-base">Filter</span>
              <img src="/icons/direc-down.svg" alt="Down" class="w-6 h-6" />
            </button>
            <button class="flex items-center px-4 py-2 text-black bg-white rounded-sm outline-1 outline-gray-200 gap-2">
              <img src="/icons/calendar.svg" alt="Calendar" class="w-6 h-6" />
              <span class="text-sm sm:text-base">This Month</span>
              <img src="/icons/direc-down.svg" alt="Down" class="w-6 h-6" />
            </button>
          </div>
        </div>
        <div class="pt-4"></div>

        <div class="bg-[#FAFAFA] p-4 rounded-lg overflow-x-auto">
          <div class="grid grid-cols-[3fr_3fr_3fr_3fr_3fr] gap-6 text-sm font-semibold text-gray-700">
            <div>Function Name</div>
            <div>Last Changed By</div>
            <div>Created At</div>
            <div>Event</div>
            <div>Actions</div>
          </div>
        </div>

        <div v-for="i in 1" :key="i" class="grid grid-cols-5 gap-6 p-4 border-b border-gray-200">
          <div class="flex items-center gap-3 min-w-0">
            <div
              class="w-8 h-8 sm:w-10 sm:h-10 rounded-full bg-gray-300 flex items-center justify-center flex-shrink-0">
              <span class="text-white font-semibold text-sm sm:text-base">U</span>
            </div>
            <div class="text-[#42489E] whitespace-nowrap overflow-hidden text-ellipsis">
              User {{ i }}
            </div>
          </div>
          <div>John Doe</div>
          <div>2021-28-12 12:00 EST</div>
          <div>No Event</div>

          <div class="relative">
            <button @click="toggleDropdown(i)" class="flex items-center">
              <img src="/icons/dot-three.svg" alt="dots" class="w-6 h-6" />
            </button>

            <div v-if="showDropdown === i"
              class="absolute right-0 bg-white rounded-md mt-2 w-48 z-10 border border-gray-200">
              <ul class="text-sm text-gray-700">
                <li v-for="(option, index) in menuOptions" :key="index">
                  <button @click="selectAction(option.action)" class="w-full text-left px-4 py-2">
                    {{ option.label }}
                  </button>
                  <div v-if="index !== menuOptions.length - 1" class="mx-auto my-1 w-4/5 border-t border-gray-300">
                  </div>
                </li>
              </ul>
            </div>
          </div>
        </div>
      </div>

      <div class="pt-24"></div>
      <div class="flex flex-col items-center justify-center gap-4 bg-white p-6">
        <img src="/icons/Crown.png" alt="Crown" />
        <div class="text-center text-xl font-bold pb-4">
          Upgrade To Access the full features and create more functions
        </div>
        <button @click="openUpgradePlan"
          class="px-4 py-2 text-white bg-[#42489E] rounded-sm outline-1 outline-gray-200">
          Upgrade Plan
        </button>
      </div>
    </div>

    <div v-else>
      <component :is="activeComponent" />
    </div>
  </div>
</template>

<style scoped>
button {
  cursor: pointer;
}
</style>
