<script setup>
import { ref, onMounted, watch, computed, shallowRef } from 'vue'
import axios from 'axios'
import { v4 as uuidv4 } from 'uuid'
import ProjectDropdown from '../shared/ProjectDropdown.vue'
import { useApiV1BaseUrl } from '~/composables/useApiBaseUrl'

// ------------------ STATE ------------------
const functionsList = ref([])
const loading = ref(false)
const errorMessage = ref('')
const selectedProject = ref(null)
const currentProject = ref(null)
const projects = ref([])
const organization = ref('')
const showDropdown = ref(null)
const projectExists = ref(false)
const projectName = ref('')
const showModal = ref(false)

// pagination state
const pageSize = ref(5)
const currentPage = ref(1)

// dropdown options
const menuOptions = ref([
  { label: 'View Details', action: 'view' },
  { label: 'Edit Function', action: 'edit' },
  { label: 'Delete', action: 'delete' }
])

// ------------------ LOAD PROJECT ------------------
const loadProject = () => {
  const projectData = localStorage.getItem('project_created')
  const orgData = localStorage.getItem('organization_name')

  if (projectData) {
    try {
      const parsed = JSON.parse(projectData)
      currentProject.value = parsed
      selectedProject.value = parsed
      projects.value = [parsed]
      projectExists.value = true
      organization.value = parsed.organization_name || orgData || ''
    } catch (e) {
      console.error('Error parsing project data:', e)
    }
  } else if (orgData) {
    organization.value = orgData
  }
}

// ------------------ FETCH FUNCTIONS ------------------
const fetchFunctions = async () => {
  if (!selectedProject.value?.id) return
  loading.value = true
  errorMessage.value = ''

  const idToken = localStorage.getItem('idToken')
  if (!idToken) {
    errorMessage.value = 'Authentication token not found.'
    loading.value = false
    return
  }

  try {
    const response = await axios.get(
      `${useApiV1BaseUrl()}/admin/functions/${selectedProject.value.id}`,
      {
        headers: {
          Authorization: `Bearer ${idToken}`,
          'Content-Type': 'application/json',
        },
      }
    )

    if (response.data?.data) {
      functionsList.value = response.data.data
      console.log('✅ Loaded functions:', functionsList.value)
    }
  } catch (err) {
    console.error('❌ Fetch functions error:', err)
    errorMessage.value = 'Failed to load functions.'
  } finally {
    loading.value = false
  }
}

// ------------------ PAGINATION ------------------
const totalPages = computed(() => Math.ceil(functionsList.value.length / pageSize.value))
const paginatedFunctions = computed(() => {
  const start = (currentPage.value - 1) * pageSize.value
  return functionsList.value.slice(start, start + pageSize.value)
})

const firstPage = () => (currentPage.value = 1)
const prevPage = () => { if (currentPage.value > 1) currentPage.value-- }
const nextPage = () => { if (currentPage.value < totalPages.value) currentPage.value++ }
const lastPage = () => (currentPage.value = totalPages.value)

// ------------------ HANDLERS ------------------
const toggleDropdown = (id) => {
  showDropdown.value = showDropdown.value === id ? null : id
}
const selectAction = (action) => {
  console.log('Selected action:', action)
  showDropdown.value = null
}
const onProjectSelected = (proj) => {
  selectedProject.value = proj
  localStorage.setItem('project_created', JSON.stringify(proj))
  fetchFunctions()
}

// ------------------ WATCH ------------------
watch(selectedProject, (newProject) => {
  if (newProject) fetchFunctions()
})

// ------------------ MOUNT ------------------
onMounted(() => {
  loadProject()
  if (selectedProject.value) fetchFunctions()
})
</script>

<template>
  <div class=" pb-6 rounded-lg max-w-full">
    <div class="pb-24"></div>

    <!-- Header -->
    <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
  <h1 class="pb-8 text-3xl font-bold">Hello User 👋</h1>
  <div class="flex justify-end">
    <ProjectDropdown :initial-project="selectedProject" @selected="onProjectSelected" />
  </div>
</div>

    <!-- Stats Cards -->
    <div class="grid grid-cols-1 sm:grid-cols-4 gap-6 mt-6 bg-white">
      <div class="bg-white p-4 border-r border-gray-300 rounded-sm ">
        <div class="flex items-center gap-2">
          <span class="w-3 h-3 rounded-full bg-blue-500"></span>
          <span class="font-semibold text-sm">Total Functions</span>
        </div>
        <div class="text-xl font-bold mt-2">{{ functionsList.length }}</div>
        <div class="text-sm font-normal mt-1 text-gray-500">Functions</div>
      </div>
      <div class="bg-white p-4  border-r border-gray-300 rounded-sm ">
        <div class="flex items-center gap-2">
          <span class="w-3 h-3 rounded-full bg-green-500"></span>
          <span class="font-semibold text-sm">Deployed Functions</span>

        </div>
        <div class="text-xl font-bold mt-2">
          {{functionsList.filter(f => f.status === 'deployed').length}}
        </div>
        <div class="text-sm font-normal mt-1 text-gray-500">Deployed Functions</div>
      </div>
      <div class="bg-white p-4 border-r border-gray-300 rounded-sm ">
        <div class="flex items-center gap-2">
          <span class="w-3 h-3 rounded-full bg-yellow-500"></span>
          <span class="font-semibold text-sm">Total Invocation</span>
        </div>
        <div class="text-xl font-bold mt-2">0</div>
        <div class="text-sm font-normal mt-1 text-gray-500">Invocation</div>
      </div>
      <div class="bg-white p-4 border-r border-gray-300 rounded-sm ">
        <div class="flex items-center gap-2">
          <span class="w-3 h-3 rounded-full bg-red-500"></span>
          <span class="font-semibold text-sm">Total Alert</span>
        </div>
        <div class="text-xl font-bold mt-2">0</div>
        <div class="text-sm font-normal mt-1 text-gray-500">Alert</div>
      </div>
    </div>

    <!-- Table -->
    <div class="mt-8 bg-white py-6">
      <!-- Header Row -->
      <div class="flex justify-between items-center mb-6 px-4 ">
        <h2 class="text-gray-800 font-semibold text-[24px]">List of Functions</h2>

        <div class="flex gap-2">
          <!-- Filter Button -->
          <button
            class="flex items-center gap-1 border border-gray-300 bg-white text-gray-700 px-4 py-3 rounded-md text-sm hover:bg-gray-50">
            <svg xmlns="http://www.w3.org/2000/svg" class="h-4 w-4" fill="none" viewBox="0 0 24 24"
              stroke="currentColor" stroke-width="2">
              <path stroke-linecap="round" stroke-linejoin="round"
                d="M3 4a1 1 0 011-1h16a1 1 0 011 1v2a1 1 0 01-.293.707L15 13.414V20a1 1 0 01-1.447.894l-4-2A1 1 0 019 18v-4.586L3.293 6.707A1 1 0 013 6V4z" />
            </svg>
            Filter
            <svg xmlns="http://www.w3.org/2000/svg" class="h-3 w-3 ml-1" viewBox="0 0 20 20" fill="currentColor">
              <path fill-rule="evenodd"
                d="M5.23 7.21a.75.75 0 011.06.02L10 10.94l3.71-3.71a.75.75 0 111.06 1.06l-4.24 4.25a.75.75 0 01-1.06 0L5.23 8.27a.75.75 0 01.02-1.06z"
                clip-rule="evenodd" />
            </svg>
          </button>

          <!-- Month Button -->
          <button
            class="flex items-center gap-1 border border-gray-300 bg-white text-gray-700 px-4 py-3 rounded-md text-sm hover:bg-gray-50">
            <svg xmlns="http://www.w3.org/2000/svg" class="h-4 w-4" fill="none" viewBox="0 0 24 24"
              stroke="currentColor" stroke-width="2">
              <path stroke-linecap="round" stroke-linejoin="round"
                d="M8 7V3m8 4V3m-9 8h10m-11 4h12a2 2 0 002-2V7a2 2 0 00-2-2H5a2 2 0 00-2 2v6a2 2 0 002 2zm0 0v4a2 2 0 002 2h6" />
            </svg>
            This Month
            <svg xmlns="http://www.w3.org/2000/svg" class="h-3 w-3 ml-1" viewBox="0 0 20 20" fill="currentColor">
              <path fill-rule="evenodd"
                d="M5.23 7.21a.75.75 0 011.06.02L10 10.94l3.71-3.71a.75.75 0 111.06 1.06l-4.24 4.25a.75.75 0 01-1.06 0L5.23 8.27a.75.75 0 01.02-1.06z"
                clip-rule="evenodd" />
            </svg>
          </button>
        </div>
      </div>

      <!-- Table Header -->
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
      <div v-if="loading" class="text-center py-6 text-gray-500">Loading functions...</div>
      <!-- Error -->
      <div v-if="errorMessage" class="text-center py-6 text-red-500">{{ errorMessage }}</div>

      <!-- Data Rows -->
      <div v-for="(func, index) in functionsList" :key="func.id"
        class="grid grid-cols-6 gap-6 p-4 border-b border-gray-200">
        <div class="font-medium text-gray-700 truncate">{{ func.name }}</div>

        <div class="flex items-center gap-3 min-w-0">
          <div class="w-8 h-8 sm:w-10 sm:h-10 rounded-full bg-gray-300 flex items-center justify-center flex-shrink-0">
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
          <span class="bg-[#019270] text-white rounded-full md:text-[14px] sm:px-10 sm:py-2 px-2 py-0.5 truncate">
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

    <!-- Pagination -->
    <div v-if="totalPages > 1" class="flex justify-between items-center mt-4 text-sm text-gray-600">
      <div>Page {{ currentPage }} of {{ totalPages }}</div>
      <div class="flex items-center gap-1">
        <button @click="firstPage" class="px-2 py-1 border rounded hover:bg-gray-200">&lt;&lt;</button>
        <button @click="prevPage" class="px-2 py-1 border rounded hover:bg-gray-200">&lt;</button>
        <span>{{ currentPage }}</span>
        <button @click="nextPage" class="px-2 py-1 border rounded hover:bg-gray-200">&gt;</button>
        <button @click="lastPage" class="px-2 py-1 border rounded hover:bg-gray-200">&gt;&gt;</button>
      </div>
    </div>
  </div>
</template>

<style scoped>
button {
  cursor: pointer;
}
</style>
