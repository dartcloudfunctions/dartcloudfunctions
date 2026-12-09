<script setup>
import { ref, onMounted, watch } from 'vue'
import axios from 'axios'

import SandSchedules from './SandSchedules.vue'
import SandLogs from './SandLogs.vue'
import SandCreateFunc from './CreateAndEditFunc/SandCreateFunc.vue'
import SettingsPlan from '../shared/SettingsPlan.vue'
import ProjectDropdown from '../shared/ProjectDropdown.vue'
import { useApiV1BaseUrl } from '~/composables/useApiBaseUrl'
import { getTenantRequestHeaders } from '~/composables/useTenantOrganization'

// --- State ---
const functionsList = ref([])
const loading = ref(false)
const errorMessage = ref('')
const idToken = localStorage.getItem('idToken')

// UI control
const activeComponent = ref(null)
const selectedTab = ref('Deployed')
const showDropdown = ref(null)
const menuOptions = ref([
  { label: 'View Details', action: 'view' },
  { label: 'Edit Function', action: 'edit' },
  { label: 'Delete', action: 'delete' }
])

// Selected project
const selectedProject = ref(null)
const organization = ref(localStorage.getItem('organization_name') || '')

// --- Fetch Functions Dynamically ---
const fetchFunctions = async () => {
  if (!selectedProject.value?.id) return

  loading.value = true
  errorMessage.value = ''

  try {
    const response = await axios.get(
      `${useApiV1BaseUrl()}/functions/${selectedProject.value.id}`,
      {
        headers: getTenantRequestHeaders(idToken),
      }
    )

    if (response.data?.data) {
      functionsList.value = response.data.data
      console.log("Loaded functions:", functionsList.value)
    }
  } catch (err) {
    console.error("Fetch functions error:", err.response?.status, err.response?.data || err.message)
    errorMessage.value = 'Failed to load functions.'
  } finally {
    loading.value = false
  }
}

// --- Watch selected project ---
watch(selectedProject, (newProject) => {
  if (newProject) fetchFunctions()
})

// --- Tab Selection ---
const selectTab = (tab) => {
  selectedTab.value = tab
}

// --- Dropdown Actions ---
const toggleDropdown = (index) => {
  showDropdown.value = showDropdown.value === index ? null : index
}

const selectAction = (action) => {
  console.log('Selected action:', action)
  showDropdown.value = null
}

// --- Switch View ---
const switchView = (view) => {
  if (view === 'Plan') activeComponent.value = SettingsPlan
}

// --- On Mounted: load project from localStorage if exists ---
onMounted(() => {
  const savedProject = JSON.parse(localStorage.getItem('project_created') || null)
  if (savedProject) {
    selectedProject.value = savedProject
    fetchFunctions() // table automatically load ho jaaye
  }
})

const onProjectSelected = (proj) => {
  selectedProject.value = proj        // selected project set karo
  localStorage.setItem('project_created', JSON.stringify(proj)) // local me save karo
  fetchFunctions()                    // functions load karo
}

</script>

<template>
  <!-- <div class="bg-white p-12 rounded-lg min-w-[320px] max-w-full"> -->
    <div class="pb-24"></div>

    <!-- Dynamically rendered views -->
    <component v-if="activeComponent" :is="activeComponent" />

    <div v-else>
      <h1 class="text-3xl font-bold">Functions</h1>
      <p class="text-gray-400 mt-2">
        Here you can manage and review your deployed and draft functions.
      </p>

      <!-- Project Dropdown -->
      <ProjectDropdown @selected="onProjectSelected" :organization="organization" :initial-project="selectedProject" />


      <!-- Tabs + Create -->
      <div class="flex justify-between items-center mb-6 mt-4">
        <div class="flex gap-4">
          <span class="cursor-pointer py-2 rounded-lg text-gray-500"
            :class="{ 'text-green-600 font-semibold': selectedTab === 'Deployed' }" @click="selectTab('Deployed')">
            Deployed
          </span>
          <span class="cursor-pointer py-2 rounded-lg text-gray-500"
            :class="{ 'text-green-600 font-semibold': selectedTab === 'Draft' }" @click="selectTab('Draft')">
            Draft
          </span>
        </div>

        <button data-tour="create-function-btn" @click="activeComponent = SandCreateFunc" class="px-4 py-2 bg-[#42489E] text-white rounded-lg gap-2">
          Create Function
        </button>
      </div>

      <!-- Table Section -->
      <div class="mt-6 bg-white p-4 rounded-sm outline-1 outline-gray-200">
        <div class="flex justify-between items-center mb-4">
          <h1 class="text-lg">List of Functions</h1>
        </div>

        <!-- Headers -->
        <div class="bg-[#FAFAFA] p-4 rounded-lg overflow-x-auto">
          <div class="grid grid-cols-[3fr_3fr_3fr_3fr_2.5fr_3fr] gap-6 text-sm font-semibold text-gray-700">
            <div>Function Name</div>
            <div>Last Changed By</div>
            <div>Created At</div>
            <div>Description</div>
            <div>Status</div>
            <div>Actions</div>
          </div>
        </div>

        <!-- Loading -->
        <div v-if="loading" class="text-center py-6 text-gray-500">
          Loading functions...
        </div>

        <!-- Error -->
        <div v-if="errorMessage" class="text-center py-6 text-red-500">
          {{ errorMessage }}
        </div>

        <!-- Data Rows -->
        <div v-for="(func, index) in functionsList" :key="func.id"
          class="grid grid-cols-6 gap-6 p-4 border-b border-gray-200">
          <div class="font-medium text-gray-700 truncate">{{ func.name }}</div>

          <div class="flex items-center gap-3 min-w-0">
            <div
              class="w-8 h-8 sm:w-10 sm:h-10 rounded-full bg-gray-300 flex items-center justify-center flex-shrink-0">
              <span class="text-white font-semibold text-sm sm:text-base">
                {{ func.last_change_by ? func.last_change_by[0].toUpperCase() : 'U' }}
              </span>
            </div>
            <div class="text-[#42489E] whitespace-nowrap overflow-hidden text-ellipsis">
              {{ func.last_change_by }}
            </div>
          </div>

          <div>{{ new Date(func.created_at).toLocaleString() }}</div>
          <div>{{ func.description }}</div>

          <div class="flex items-center gap-2">
            <span class="bg-[#019270] text-white rounded-full md:text-[10px] sm:px-4 sm:py-2 px-2 py-0.5 truncate">
              {{ func.status }}
            </span>
          </div>

          <div class="relative">
            <button @click="toggleDropdown(index)" class="flex items-center">
              <img src="/icons/dot-three.svg" alt="dots" class="w-6 h-6" />
            </button>

            <div v-if="showDropdown === index"
              class="absolute right-0 bg-white rounded-md mt-2 w-48 z-10 border border-gray-200">
              <ul class="text-sm text-gray-700">
                <li v-for="(option, i) in menuOptions" :key="i">
                  <button @click="selectAction(option.action)" class="w-full text-left px-4 py-2">
                    {{ option.label }}
                  </button>
                  <div v-if="i !== menuOptions.length - 1" class="mx-auto my-1 w-4/5 border-t border-gray-300"></div>
                </li>
              </ul>
            </div>
          </div>
        </div>
      </div>

      <!-- Upgrade Plan Section -->
      <div class="pt-24"></div>
      <div class="flex flex-col items-center justify-center gap-4 bg-white p-6">
        <img src="/icons/Crown.png" alt="Crown" />
        <div class="text-center text-xl font-bold pb-4">
          Upgrade To Access the full features and create more functions
        </div>
        <button @click="switchView('Plan')"
          class="px-4 py-2 text-white bg-[#42489E] rounded-sm outline-1 outline-gray-200">
          Upgrade Plan
        </button>
      </div>
    </div>
  <!-- </div> --->
</template>
