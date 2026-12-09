<script setup>
import { ref, onMounted, computed } from 'vue'
import axios from 'axios'
import ProjectDropdown from '../shared/ProjectDropdown.vue'

import { useApiV1BaseUrl } from '~/composables/useApiBaseUrl'
import { useTenant } from '~/composables/useTenant'
import { getTenantRequestHeaders } from '~/composables/useTenantOrganization'

import EntFuncs from '../components/enterprise/function-steps/FuncStepOne.vue'
import FunctionDetails from '../components/enterprise/FunctionDetails.vue'

const activeView = ref('list') // 👈 ADD THIS
const selectedFunction = ref(null)

const userName = ref('User')

const loadUserName = () => {
  const name = localStorage.getItem('userName')

  if (name) {
    // optional: first name only
    userName.value = name.split(' ')[0]
  }
}

// ------------------ STATE ------------------
const functionsList = ref([])
const loading = ref(false)
const errorMessage = ref('')
const selectedProject = ref(null)
const organization = ref('')
const showDropdown = ref(null)
const { fetchTenant } = useTenant()

// pagination state
const pageSize = ref(5)
const currentPage = ref(1)

// dropdown options
const menuOptions = ref([
  { label: 'View Details', action: 'view' },
  { label: 'Edit Function', action: 'edit' },
  { label: 'Delete', action: 'delete' }
])

const showDeleteModal = ref(false)
const functionToDelete = ref(null)
const deleting = ref(false)
const deleteError = ref('')

const deployedFunctions = ref([])
const deployedLoading = ref(false)

const isActionDisabled = (action, func) => {
  const status = getDisplayStatus(func)

  if (action === 'edit') return ['deploying', 'building'].includes(status)

  return false
}

// ------------------ LOAD PROJECT ------------------
const loadProject = () => {
  const projectData = localStorage.getItem('project_created')
  // Support both keys used in your app
  const orgData = localStorage.getItem('organization_name') || localStorage.getItem('current_organization')

  if (projectData) {
    try {
      const parsed = JSON.parse(projectData)
      // Safety check: ensure parsed is the project object, not a wrapper
      const projectObj = parsed.data ? parsed.data : parsed;

      if (projectObj && projectObj.id) {
        selectedProject.value = projectObj
        organization.value = projectObj.organization_name || orgData || ''
        console.log("✅ Parent loaded project:", projectObj.project_name)
      }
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

  try {
    const response = await axios.get(
      `${useApiV1BaseUrl()}/functions/${selectedProject.value.id}`,
      {
        headers: getTenantRequestHeaders(localStorage.getItem('idToken')),
      }
    )

    functionsList.value = response.data?.data || []

    // ✅ ALSO FETCH DEPLOYED
    await fetchDeployedFunctions()

  } catch (err) {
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
const toggleDropdown = (index) => {
  showDropdown.value = showDropdown.value === index ? null : index
}

// const emit = defineEmits(['openFunctionTable'])

const selectAction = (action, func) => {
  showDropdown.value = null

  if (isActionDisabled(action, func)) {
    errorMessage.value = "Action not allowed for this function."
    return
  }

  if (action === 'view') {
    selectedFunction.value = func
    activeView.value = 'details'
  }

  if (action === 'edit') {
    selectedFunction.value = func
    activeView.value = 'create'

    localStorage.setItem("edit_mode", "true")
    localStorage.setItem("edit_function", JSON.stringify(func))
    localStorage.setItem("funcName", func.name || "")
    localStorage.setItem("funcDescription", func.description || "")
    localStorage.setItem("access", func.access_management || "private")
  }

  if (action === 'delete') {
    functionToDelete.value = func
    deleteError.value = ''
    showDeleteModal.value = true
  }
}

const deleteFunction = async () => {
  if (!functionToDelete.value?.id) return

  deleting.value = true
  deleteError.value = ''

  try {
    await axios.delete(
      `${useApiV1BaseUrl()}/functions/${functionToDelete.value.id}`,
      {
        headers: getTenantRequestHeaders(localStorage.getItem('idToken')),
      }
    )

    // ✅ success
    showDeleteModal.value = false
    functionToDelete.value = null
    await fetchFunctions()

  } catch (err) {
    const code = err.response?.data?.error?.code

    if (code === 'FUNCTION_DELETE_CONFLICT') {
      deleteError.value = 'Function is still deployed. Please undeploy first.'
      return
    }

    deleteError.value =
      err.response?.data?.error?.message ||
      'Failed to delete function'
  } finally {
    deleting.value = false
  }
}

// Handler for when Dropdown (child) selects a project
const onProjectSelected = (proj) => {
  console.log("Parent received selection:", proj)
  selectedProject.value = proj
  // Ensure consistency in storage
  localStorage.setItem('project_created', JSON.stringify(proj))
  fetchFunctions()
}

// ------------------ MOUNT ------------------
onMounted(() => {
  loadUserName()

  loadProject()

  fetchTenant({ force: true }).then(currentTenant => {
    if (currentTenant?.name) {
      organization.value = currentTenant.name
    }
  })

  // If we found a project in storage, fetch functions immediately
  if (selectedProject.value) {
    fetchFunctions()
  }
})

const deploymentStatusMap = ref({})

const getDisplayStatus = (func) => {
  const liveStatus =
    deploymentStatusMap.value[func.latest_deployment_id] ||
    deploymentStatusMap.value[func.id]

  if (liveStatus) return liveStatus

  if (func.latest_deployment_status) {
    if (
      func.latest_deployment_status === 'succeeded' &&
      func.status === 'undeployed'
    ) {
      return 'undeployed'
    }
    return func.latest_deployment_status
  }

  return func.status || "unknown"
}

const getStatusClass = (func) => {
  const status = getDisplayStatus(func)

  if (status === 'succeeded') return 'bg-green-600'
  if (status === 'failed') return 'bg-red-600'
  if (['queued', 'building', 'deploying'].includes(status)) return 'bg-yellow-500'

  return 'bg-gray-500'
}

const fetchDeployedFunctions = async () => {
  if (!selectedProject.value?.id) return

  deployedLoading.value = true

  try {
    const res = await axios.get(
      `${useApiV1BaseUrl()}/functions/${selectedProject.value.id}/deployed`,
      {
        headers: getTenantRequestHeaders(localStorage.getItem('idToken'))
      }
    )

    deployedFunctions.value = res.data?.data || []

    console.log("✅ Deployed functions:", deployedFunctions.value)

  } catch (err) {
    console.error("❌ Failed to fetch deployed functions:", err)
  } finally {
    deployedLoading.value = false
  }
}

const formatDate = (value) => {
  if (!value) return '-'
  const date = new Date(value)
  return Number.isNaN(date.getTime()) ? '-' : date.toLocaleString()
}
</script>

<template>
  <!-- CREATE VIEW -->
  <div v-if="activeView === 'create'" class="pt-24 px-6">
    <EntFuncs @back="activeView = 'list'" />
  </div>

  <!-- DETAILS VIEW -->
  <div v-else-if="activeView === 'details'" class="pt-24 px-6">
    <FunctionDetails :functionData="selectedFunction" @back="activeView = 'list'" />
  </div>
  <div v-else class=" pb-16 rounded-lg max-w-full">
    <div class="pb-24"></div>

    <!-- Header -->
    <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
      <h1 class="pb-8 text-3xl font-bold">
        Hello {{ userName }} 👋
      </h1>
      <div class="flex justify-end">
        <ProjectDropdown :initial-project="selectedProject" :organization="organization"
          @selected="onProjectSelected" />
      </div>
    </div>

    <!-- Stats Cards -->
    <div data-tour="dashboard-metrics" class="grid grid-cols-1 sm:grid-cols-4 gap-6 mt-6 bg-white">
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
          {{ deployedFunctions.length }}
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
    <div class="dashboard-functions-table mt-8 bg-white py-6">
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

      <!-- Empty State -->
      <div v-else-if="!functionsList.length" class="text-center py-10 text-gray-500">
        No functions found for this project.
      </div>

      <!-- Data Rows -->
      <div v-for="(func, index) in functionsList" :key="func.id"
        class="grid grid-cols-[3fr_3fr_3fr_3fr_2.5fr_3fr] gap-6 p-4 border-b border-gray-200">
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

        <div>{{ formatDate(func.created_at) }}</div>
        <div>{{ func.description || '-' }}</div>

        <div class="flex items-center gap-2">
          <span class="bg-green-800 text-white rounded-full px-3 py-1 text-sm" :class="getStatusClass(func)">
            {{ getDisplayStatus(func) }}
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
                <button @click.stop="selectAction(option.action, func)"
                  :disabled="isActionDisabled(option.action, func)"
                  class="w-full text-left px-4 py-2 disabled:text-gray-400 disabled:cursor-not-allowed">
                  {{ option.label }}
                </button>

                <div v-if="i !== menuOptions.length - 1" class="mx-auto my-1 w-4/5 border-t border-gray-300"></div>
              </li>
            </ul>
          </div>
        </div>
      </div>
    </div>
  </div>
  <!-- DELETE MODAL -->
  <div v-if="showDeleteModal" class="fixed inset-0 bg-black bg-opacity-40 flex items-center justify-center z-50">
    <div class="bg-white rounded-lg p-6 w-full max-w-md shadow-lg">

      <h2 class="text-lg font-semibold mb-4">Delete Function</h2>

      <p class="text-gray-600 mb-6">
        Are you sure you want to delete
        <span class="font-semibold">{{ functionToDelete?.name }}</span>?
        This action cannot be undone.
      </p>

      <p v-if="deleteError" class="text-red-600 text-sm mb-3">
        {{ deleteError }}
      </p>

      <div class="flex justify-end gap-3">
        <button @click="showDeleteModal = false" class="px-4 py-2 bg-gray-200 rounded-md">
          Cancel
        </button>

        <button @click="deleteFunction" :disabled="deleting"
          class="px-4 py-2 bg-red-600 text-white rounded-md disabled:opacity-50">
          {{ deleting ? 'Deleting...' : 'Delete' }}
        </button>
      </div>

    </div>
  </div>
</template>

<style scoped>
button {
  cursor: pointer;
}
</style>
