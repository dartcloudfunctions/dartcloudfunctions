<script setup>
import { ref, shallowRef, onMounted, computed, watch } from 'vue'
import axios from 'axios'

// Components
import SandSchedules from './SandSchedules.vue'
import SandLogs from './SandLogs.vue'
import SandEditFunc from './SandEditFunc.vue'
import EntSettingsPlan from '../shared/SettingsPlan.vue'
import ProjectDropdown from '../shared/ProjectDropdown.vue'
import { useApiV1BaseUrl, useSandboxApiBaseUrl } from '~/composables/useApiBaseUrl'
import { getTenantRequestHeaders } from '~/composables/useTenantOrganization'

// ------------------ STATE ------------------
const activeComponent = shallowRef(null)
const viewedFunctionId = ref('')
const showDropdown = ref(null)
const showModal = ref(false)
const projectExists = ref(false)
const currentProject = ref(null)
const selectedProject = ref(null)
const projects = ref([])
const organization = ref('')
const projectName = ref('')
const errorMessage = ref('')
const loading = ref(false)
const functionsList = ref([])
const sandboxStatus = ref(null)
const sandboxStatusLoading = ref(false)
const API_BASE = useApiV1BaseUrl()
const SANDBOX_API_BASE = useSandboxApiBaseUrl()

// ------------------ MENU OPTIONS ------------------
const menuOptions = [
  { label: 'Schedules', action: 'Schedules' },
  { label: 'Logs', action: 'Logs' },
  { label: 'Redeploy function', action: 'Redeploy' },
  { label: 'Undeploy function', action: 'Undeploy' },
  { label: 'View function', action: 'View' },
]

// ------------------ ACTIONS ------------------
const toggleDropdown = (index) => {
  showDropdown.value = showDropdown.value === index ? null : index
}

const selectAction = (action, functionId) => {
  if (action === 'Schedules') activeComponent.value = SandSchedules
  else if (action === 'Logs') activeComponent.value = SandLogs
  else if (action === 'View') {
    viewedFunctionId.value = functionId || ''
    activeComponent.value = SandEditFunc
  }
  showDropdown.value = null
}

const openUpgradePlan = () => {
  activeComponent.value = EntSettingsPlan
}

const formatDateTime = (value) => {
  if (!value) return ''

  return new Date(value).toLocaleString([], {
    month: 'short',
    day: 'numeric',
    year: 'numeric',
    hour: 'numeric',
    minute: '2-digit',
  })
}

const fetchSandboxStatus = async () => {
  sandboxStatusLoading.value = true

  const idToken = localStorage.getItem('idToken')
  if (!idToken) {
    sandboxStatusLoading.value = false
    return
  }

  try {
    const response = await fetch(`${SANDBOX_API_BASE}/status`, {
      method: 'GET',
      headers: getTenantRequestHeaders(idToken),
    })

    if (!response.ok) {
      throw new Error(`Sandbox status request failed: ${response.status}`)
    }

    const payload = await response.json()
    sandboxStatus.value = payload.data || null
  } catch (err) {
    console.error('Failed to load sandbox status:', err)
  } finally {
    sandboxStatusLoading.value = false
  }
}

// ------------------ LOAD PROJECT ------------------
const loadProject = () => {
  const projectData = localStorage.getItem('project_created')
  const orgData = localStorage.getItem('organization_name')

  if (projectData) {
    try {
      const parsed = JSON.parse(projectData)
      currentProject.value = parsed
      selectedProject.value = parsed
      projects.value.push(parsed)
      projectExists.value = true
      organization.value = parsed.organization_name || orgData || ''
    } catch (e) {
      console.error('Error parsing project data:', e)
    }
  } else if (orgData) {
    organization.value = orgData
  }
}

const fetchProjectUsage = async (idToken) => {
  const response = await fetch(
    `${API_BASE}/projects-usage/${encodeURIComponent(organization.value)}`,
    {
      method: 'GET',
      headers: getTenantRequestHeaders(idToken),
    },
  )

  if (!response.ok) return null

  const responseData = await response.json()
  return responseData.data || null
}

const buildProjectLimitMessage = (usage) => {
  const maxAllowed = usage?.maxAllowed
  const planType = usage?.planType || 'current'

  if (maxAllowed === -1) {
    return `Project creation is currently unavailable for your ${planType} plan.`
  }

  return `You have reached the maximum number of projects (${maxAllowed}) for your ${planType} plan. Please upgrade to create more projects.`
}

// ------------------ CREATE PROJECT ------------------
const createProject = async () => {
  loading.value = true
  errorMessage.value = ''

  const idToken = localStorage.getItem('idToken')
  if (!idToken) {
    errorMessage.value = 'Authentication token not found. Please log in again.'
    loading.value = false
    return
  }

  const apiUrl = `${API_BASE}/create-projects`

  try {
    const usage = await fetchProjectUsage(idToken)
    if (usage && usage.canCreateMore === false) {
      errorMessage.value = buildProjectLimitMessage(usage)
      return
    }

    const payload = {
      organization_name: organization.value,
      project_name: projectName.value,
    }

    const response = await fetch(apiUrl, {
      method: 'POST',
      headers: getTenantRequestHeaders(idToken),
      body: JSON.stringify(payload),
    })

    if (!response.ok) {
      const errorData = await response.json().catch(() => null)
      if (errorData?.error?.code === 'SANDBOX_EXPIRED') {
        throw new Error(
          `Your sandbox has expired. Upgrade before ${formatDateTime(errorData?.error?.purgeAt)} to keep your data.`,
        )
      }
      throw new Error(errorData?.error?.message || `API request failed: ${response.status}`)
    }

    const responseData = await response.json()
    const project = responseData.data || responseData
    console.log('✅ Project created:', project)

    localStorage.setItem('project_created', JSON.stringify(project))
    localStorage.setItem('current_organization', project.organization_name || organization.value)
    localStorage.setItem('organization_name', project.organization_name || organization.value)
    currentProject.value = project
    selectedProject.value = project
    projects.value.push(project)
    projectExists.value = true
    showModal.value = false
  } catch (err) {
    console.error('❌ Error creating project:', err)
    errorMessage.value = err.message || 'Failed to create project. Please try again.'
  } finally {
    loading.value = false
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
      `${useApiV1BaseUrl()}/functions/${selectedProject.value.id}`,
      {
        headers: getTenantRequestHeaders(idToken),
      },
    )

    if (response.data?.data) {
      functionsList.value = response.data.data
      console.log('Loaded functions:', functionsList.value)
    }
  } catch (err) {
    console.error('Fetch functions error:', err.response?.status, err.response?.data || err.message)
    const apiError = err.response?.data?.error
    if (apiError?.code === 'SANDBOX_EXPIRED') {
      errorMessage.value = `Sandbox access has ended. Upgrade before ${formatDateTime(apiError?.purgeAt)} to keep your tenant and data.`
    } else if (apiError?.code === 'SANDBOX_PURGED') {
      errorMessage.value = 'Sandbox grace period has ended. This tenant is queued for deletion.'
    } else {
      errorMessage.value = 'Failed to load functions.'
    }
  } finally {
    loading.value = false
  }
}

// ------------------ WATCHERS ------------------
watch(selectedProject, (newProject) => {
  if (newProject && !sandboxStatus.value?.isExpired) fetchFunctions()
})

// ------------------ MOUNT ------------------
onMounted(async () => {
  loadProject()
  await fetchSandboxStatus()
  if (selectedProject.value && !sandboxStatus.value?.isExpired) {
    fetchFunctions()
  }
})

// ------------------ HANDLERS ------------------
const onProjectSelected = (proj) => {
  selectedProject.value = proj
  localStorage.setItem('project_created', JSON.stringify(proj))
  fetchFunctions()
}

// ------------------ COMPUTED ------------------
const projectsList = computed(() => projects.value)
const sandboxNotice = computed(() => {
  const status = sandboxStatus.value

  if (!status) {
    return {
      title: 'Sandbox Notice',
      body: 'Your sandbox runs for 7 days. Upgrade to a paid plan before it ends to retain your tenant and data.',
      meta: '',
    }
  }

  if (status.isExpired) {
    return {
      title: status.isInGracePeriod ? 'Sandbox Expired' : 'Sandbox Ending',
      body: status.isInGracePeriod
        ? `Sandbox access has ended. Upgrade before ${formatDateTime(status.purgeAt)} to keep your tenant and data.`
        : 'Sandbox access has ended and cleanup is pending.',
      meta: status.purgeAt ? `Data purge scheduled for ${formatDateTime(status.purgeAt)}.` : '',
    }
  }

  if (status.isExpiringSoon) {
    return {
      title: 'Sandbox Expiring Soon',
      body: `Your sandbox expires in ${status.daysRemaining} day${status.daysRemaining === 1 ? '' : 's'} and ${status.hoursRemaining} hour${status.hoursRemaining === 1 ? '' : 's'}. Upgrade now to retain your data.`,
      meta: `Sandbox ends on ${formatDateTime(status.expiresAt)}.`,
    }
  }

  return {
    title: 'Sandbox Notice',
    body: `Your sandbox ends on ${formatDateTime(status.expiresAt)}. Upgrade to Standard or Enhanced before the purge date to retain your tenant and data.`,
    meta: status.purgeAt
      ? `If you do not upgrade, data is purged on ${formatDateTime(status.purgeAt)}.`
      : '',
  }
})
</script>

<template>
  <div class="bg-white p-12 rounded-lg min-w-[320px] max-w-full">
    <!-- If no active component -->
    <div v-if="!activeComponent">
      <div class="pb-24"></div>
      <ProjectDropdown
        data-tour="project-selector"
        @selected="onProjectSelected"
        :organization="organization"
        :initial-project="selectedProject"
      />

      <div
        v-if="errorMessage"
        class="mt-6 rounded-xl border border-amber-200 bg-amber-50 px-4 py-3 text-sm text-amber-900"
      >
        {{ errorMessage }}
      </div>

      <!-- Function boxes -->
      <div class="grid grid-cols-1 sm:grid-cols-4 gap-6 mt-6" data-tour="dashboard-metrics">
        <div class="bg-white p-4 rounded-sm outline-1 outline-gray-200">
          <div class="flex items-center justify-start">
            <span class="inline-block w-3 h-3 rounded-full bg-blue-500"></span>
            <span class="font-semibold text-sm sm:text-base pl-2">Total Functions</span>
          </div>
          <div class="text-xl font-bold mt-2">{{ functionsList.length }}</div>
          <div class="text-gray-500 text-xs xs:text-base">Functions</div>
        </div>

        <div class="bg-white p-4 rounded-sm outline-1 outline-gray-200">
          <div class="flex items-center justify-start">
            <span class="inline-block w-3 h-3 rounded-full bg-green-500"></span>
            <span class="font-semibold text-sm sm:text-base pl-2">Deployed Functions</span>
          </div>
          <div class="text-xl font-bold mt-2">0</div>
          <div class="text-gray-500 text-xs xs:text-base">Deployed Functions</div>
        </div>

        <div class="bg-white p-4 rounded-sm outline-1 outline-gray-200">
          <div class="flex items-center justify-start">
            <span class="inline-block w-3 h-3 rounded-full bg-yellow-500"></span>
            <span class="font-semibold text-sm sm:text-base pl-2">Total Invocation</span>
          </div>
          <div class="text-xl font-bold mt-2">0</div>
          <div class="text-gray-500 text-xs xs:text-base">Invocations</div>
        </div>

        <div class="bg-white p-4 rounded-sm outline-1 outline-gray-200">
          <div class="flex items-center justify-start">
            <span class="inline-block w-3 h-3 rounded-full bg-red-500"></span>
            <span class="font-semibold text-sm sm:text-base pl-2">Total Alert</span>
          </div>
          <div class="text-xl font-bold mt-2">0</div>
          <div class="text-gray-500 text-xs xs:text-base">Alert</div>
        </div>
      </div>

      <!-- List of Functions Table -->
      <div
        class="dashboard-functions-table mt-6 bg-white p-4 rounded-sm outline-1 outline-gray-200"
      >
        <div class="flex justify-between items-center mb-4">
          <h1 class="text-lg">List of Functions</h1>
        </div>

        <div class="bg-[#FAFAFA] p-4 rounded-lg overflow-x-auto">
          <div
            class="grid grid-cols-[3fr_3fr_3fr_3fr_3fr] gap-6 text-sm font-semibold text-gray-700"
          >
            <div>Function Name</div>
            <div>Last Changed By</div>
            <div>Created At</div>
            <div>Event</div>
            <div>Actions</div>
          </div>
        </div>

        <div
          v-for="(func, index) in functionsList"
          :key="func.id"
          class="grid grid-cols-6 gap-6 p-4 border-b border-gray-200"
        >
          <div class="font-medium text-gray-700 truncate">{{ func.name }}</div>

          <div class="flex items-center gap-3 min-w-0">
            <div
              class="w-8 h-8 sm:w-10 sm:h-10 rounded-full bg-gray-300 flex items-center justify-center flex-shrink-0"
            >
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
            <span
              class="bg-[#019270] text-white rounded-full md:text-[10px] sm:px-4 sm:py-2 px-2 py-0.5 truncate"
            >
              {{ func.status }}
            </span>
          </div>

          <div class="relative">
            <button @click="toggleDropdown(index)" class="flex items-center">
              <img src="/icons/dot-three.svg" alt="dots" class="w-6 h-6" />
            </button>

            <div
              v-if="showDropdown === index"
              class="absolute right-0 bg-white rounded-md mt-2 w-48 z-10 border border-gray-200"
            >
              <ul class="text-sm text-gray-700">
                <li v-for="(option, i) in menuOptions" :key="i">
                  <button @click="selectAction(option.action, func.id)" class="w-full text-left px-4 py-2">
                    {{ option.label }}
                  </button>
                  <div
                    v-if="i !== menuOptions.length - 1"
                    class="mx-auto my-1 w-4/5 border-t border-gray-300"
                  ></div>
                </li>
              </ul>
            </div>
          </div>
        </div>
      </div>

      <!-- Sandbox Notice -->
      <div class="pt-24"></div>
      <div
        class="dashboard-sandbox-notice flex flex-col items-center justify-center gap-4 bg-white p-6"
      >
        <img src="/icons/Crown.png" alt="Crown" />
        <div class="text-center text-xl font-bold pb-2">{{ sandboxNotice.title }}</div>
        <p class="text-center text-gray-600">
          {{ sandboxNotice.body }}
        </p>
        <p v-if="sandboxNotice.meta" class="text-center text-sm text-gray-500">
          {{ sandboxNotice.meta }}
        </p>
        <p v-if="sandboxStatusLoading" class="text-sm text-gray-400">
          Refreshing sandbox status...
        </p>
        <button
          @click="openUpgradePlan"
          class="px-4 py-2 text-white bg-[#42489E] rounded-sm outline-1 outline-gray-200"
        >
          Upgrade Plan
        </button>
      </div>
    </div>

    <!-- If active component -->
    <div v-else>
      <component :is="activeComponent" :function-id="viewedFunctionId" @close="activeComponent = null; fetchFunctions()" />
    </div>
  </div>
</template>

<style scoped>
button {
  cursor: pointer;
}
</style>
