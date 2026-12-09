<script setup>
import { ref, onMounted, defineProps, defineEmits, watch } from 'vue'
import { useApiV1BaseUrl } from '~/composables/useApiBaseUrl'
import {
  fetchCurrentTenantSummary,
  getTenantRequestHeaders,
  persistOrganizationName,
} from '~/composables/useTenantOrganization'

const props = defineProps({
  initialProject: Object,
  organization: String,
})

const emit = defineEmits(['selected'])

const projects = ref([])
const currentProject = ref(null)
const showDropdown = ref(false)
const showModal = ref(false)
const showDeleteModal = ref(false)
const loading = ref(false)
const deleting = ref(false)
const errorMessage = ref('')
const deleteErrorMessage = ref('')
const projectName = ref('')
const projectPendingDelete = ref(null)
const integrationWarning = ref(null)
const currentTenant = ref(null)

const API_BASE = useApiV1BaseUrl()

const getOrganizationName = () =>
  currentTenant.value?.name?.toString().trim() ||
  currentTenant.value?.organization_name?.toString().trim() ||
  ''

const hydrateTenantOrganization = async () => {
  currentTenant.value = await fetchCurrentTenantSummary()

  const organizationName = getOrganizationName()
  if (!organizationName) {
    throw new Error('Authenticated tenant is missing a name.')
  }

  persistOrganizationName(organizationName)
  return organizationName
}

const fetchProjectUsage = async (organizationName, idToken) => {
  if (!organizationName || !idToken) return null

  const res = await fetch(`${API_BASE}/projects-usage/${encodeURIComponent(organizationName)}`, {
    headers: getTenantRequestHeaders(idToken),
  })

  if (!res.ok) return null

  const responseData = await res.json()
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

const loadProjects = async () => {
  const organizationName = getOrganizationName()
  const idToken = localStorage.getItem('idToken')
  if (!organizationName) {
    console.warn('No organization provided.')
    return
  }

  if (!idToken) return

  loading.value = true

  try {
    const res = await fetch(`${API_BASE}/projects-list/${encodeURIComponent(organizationName)}`, {
      headers: getTenantRequestHeaders(idToken),
    })

    const data = await res.json()
    projects.value = data.data || []
  } catch (err) {
    console.error(err)
  } finally {
    loading.value = false
  }
}

watch(
  () => props.initialProject,
  (newProject) => {
    if (newProject && newProject.project_name) {
      currentProject.value = newProject
    }
  },
  { immediate: true },
)

watch(
  () => props.organization,
  (newOrg) => {
    if (newOrg && currentTenant.value) {
      loadProjects()
    }
  },
  { immediate: true },
)

onMounted(async () => {
  try {
    await hydrateTenantOrganization()
    loadProjects()
  } catch (error) {
    console.warn('Failed to hydrate tenant organization for project dropdown:', error)
    errorMessage.value = 'Unable to load your organization from the authenticated tenant.'
  }
})

const toggleDropdown = () => {
  showDropdown.value = !showDropdown.value
}

const selectProject = (proj) => {
  currentProject.value = proj
  localStorage.setItem('project_created', JSON.stringify(proj))
  persistOrganizationName(proj?.organization_name || getOrganizationName())
  emit('selected', proj)
  showDropdown.value = false
}

const openCreateProject = () => {
  showModal.value = true
  projectName.value = ''
  errorMessage.value = ''
}

const closeModal = () => {
  showModal.value = false
  errorMessage.value = ''
}

const openDeleteProject = (project) => {
  projectPendingDelete.value = project
  integrationWarning.value = null
  deleteErrorMessage.value = ''
  showDeleteModal.value = true
}

const closeDeleteModal = () => {
  if (deleting.value) return
  showDeleteModal.value = false
  projectPendingDelete.value = null
  integrationWarning.value = null
  deleteErrorMessage.value = ''
}

const applyDeletedProject = (deletedProject) => {
  projects.value = projects.value.filter((project) => project.id !== deletedProject.id)

  if (currentProject.value?.id !== deletedProject.id) return

  const nextProject = projects.value[0] || null
  if (nextProject) {
    selectProject(nextProject)
    return
  }

  currentProject.value = null
  localStorage.removeItem('project_created')
  emit('selected', null)
}

const deleteProject = async () => {
  if (deleting.value || !projectPendingDelete.value) return

  const idToken = localStorage.getItem('idToken')
  if (!idToken) {
    deleteErrorMessage.value = 'Authentication token not found.'
    return
  }

  deleting.value = true
  deleteErrorMessage.value = ''

  try {
    const res = await fetch(`${API_BASE}/delete-project`, {
      method: 'DELETE',
      headers: getTenantRequestHeaders(idToken),
      body: JSON.stringify({
        project_id: projectPendingDelete.value.id,
        confirm_integration_removal: integrationWarning.value !== null,
      }),
    })
    const responseData = await res.json().catch(() => null)

    if (!res.ok) {
      const error = responseData?.error || {}
      if (res.status === 409 && error.code === 'PROJECT_INTEGRATIONS_CONFIRMATION_REQUIRED') {
        integrationWarning.value = {
          count: error.integration_count || 0,
          providers: Array.isArray(error.providers) ? error.providers : [],
          message: error.message,
        }
        return
      }

      throw new Error(error.message || responseData?.message || `Delete failed: ${res.status}`)
    }

    const deletedProject = projectPendingDelete.value
    applyDeletedProject(deletedProject)
    showDeleteModal.value = false
    projectPendingDelete.value = null
    integrationWarning.value = null
  } catch (err) {
    deleteErrorMessage.value = err.message || 'Failed to delete project.'
  } finally {
    deleting.value = false
  }
}

const createProject = async () => {
  const idToken = localStorage.getItem('idToken')
  if (!idToken) {
    errorMessage.value = 'Authentication token not found.'
    return
  }

  if (!projectName.value.trim()) {
    errorMessage.value = 'Project name cannot be empty.'
    return
  }

  const organizationName = getOrganizationName()
  if (!organizationName) {
    try {
      await hydrateTenantOrganization()
    } catch (error) {
      errorMessage.value =
        error.message || 'Unable to load organization from the authenticated tenant.'
      return
    }
  }

  loading.value = true
  errorMessage.value = ''

  try {
    const resolvedOrganization = getOrganizationName()
    const usage = await fetchProjectUsage(resolvedOrganization, idToken)
    if (usage && usage.canCreateMore === false) {
      errorMessage.value = buildProjectLimitMessage(usage)
      loading.value = false
      return
    }

    const payload = {
      organization_name: resolvedOrganization,
      tenant_id: currentTenant.value?.id || '',
      project_name: projectName.value.trim(),
    }

    const res = await fetch(`${API_BASE}/create-projects`, {
      method: 'POST',
      headers: getTenantRequestHeaders(idToken),
      body: JSON.stringify(payload),
    })

    if (!res.ok) {
      const errorData = await res.json().catch(() => null)
      throw new Error(
        errorData?.error?.message ||
          errorData?.message ||
          `Failed to create project: ${res.status}`,
      )
    }

    const responseData = await res.json()
    const newProject = responseData.data ? responseData.data : responseData

    persistOrganizationName(resolvedOrganization)
    projects.value.push(newProject)
    selectProject(newProject)
    closeModal()
  } catch (err) {
    console.error(err)
    errorMessage.value = err.message || 'Failed to create project.'
  } finally {
    loading.value = false
  }
}
</script>

<template>
  <div class="dashboard-project-selector relative">
    <button
      data-tour="project-selector"
      @click="toggleDropdown"
      class="w-64 h-12 text-left bg-white border border-gray-300 rounded-lg px-6 py-3 shadow-sm flex justify-between items-center"
    >
      <span class="truncate font-medium">{{
        currentProject?.project_name || 'Select Project'
      }}</span>
      <img
        src="/icons/direc-down.svg"
        alt="Down"
        class="w-5 h-5 transform transition-transform"
        :class="{ 'rotate-180': showDropdown }"
      />
    </button>

    <div
      v-if="showDropdown"
      class="absolute top-full mt-2 w-64 bg-white border rounded-xl shadow-lg p-4 z-10"
    >
      <div v-if="loading" class="text-gray-400 text-sm mb-3">Loading projects...</div>

      <div v-else-if="projects.length">
        <div
          v-for="proj in projects"
          :key="proj.id"
          class="mb-3 border-b pb-2 cursor-pointer hover:bg-gray-100 p-2 rounded-md flex items-center justify-between gap-2"
          @click="selectProject(proj)"
        >
          <span class="text-lg font-medium text-gray-700">{{ proj.project_name }}</span>
          <button
            type="button"
            class="text-red-600 hover:text-red-800 text-sm font-medium"
            :aria-label="`Delete ${proj.project_name}`"
            :data-testid="`delete-project-${proj.id}`"
            @click.stop="openDeleteProject(proj)"
          >
            Delete
          </button>
        </div>
      </div>

      <div v-else class="text-gray-400 text-sm mb-3">No projects found.</div>

      <button
        @click="openCreateProject"
        class="w-full py-2 bg-[#42489E] text-white font-medium rounded-md hover:opacity-90 transition"
      >
        + Create new project
      </button>
    </div>

    <div
      v-if="showModal"
      class="fixed inset-0 bg-black bg-opacity-50 flex justify-center items-center z-50"
    >
      <div class="bg-white p-6 rounded-xl shadow-lg w-96 relative">
        <h2 class="text-xl font-bold mb-4 text-center">Create New Project</h2>
        <div class="mb-4">
          <label class="text-gray-700 text-sm">Project Name</label>
          <input
            v-model="projectName"
            type="text"
            placeholder="Enter project name"
            class="w-full border border-gray-300 rounded-md p-2 mt-1"
          />
        </div>
        <div v-if="errorMessage" class="text-red-500 text-sm mb-2">
          {{ errorMessage }}
        </div>
        <div class="flex justify-end gap-3 mt-4">
          <button class="px-4 py-2 border rounded-md hover:bg-gray-100" @click="closeModal">
            Cancel
          </button>
          <button
            class="px-4 py-2 bg-[#42489E] text-white rounded-md hover:opacity-90 transition"
            @click="createProject"
            :disabled="loading"
          >
            {{ loading ? 'Creating...' : 'Create Project' }}
          </button>
        </div>
      </div>
    </div>

    <div
      v-if="showDeleteModal"
      class="fixed inset-0 bg-black bg-opacity-50 flex justify-center items-center z-50"
      role="dialog"
      aria-modal="true"
      aria-labelledby="delete-project-title"
      data-testid="delete-project-modal"
    >
      <div class="bg-white p-6 rounded-xl shadow-lg w-96 relative">
        <h2 id="delete-project-title" class="text-xl font-bold mb-4">Delete project?</h2>
        <p class="text-gray-700 mb-3">
          Are you sure you want to delete
          <strong>{{ projectPendingDelete?.project_name }}</strong
          >? This action cannot be undone.
        </p>
        <p class="text-gray-600 text-sm mb-4">
          Delete and undeploy every function first. Deleting this project will not remove resources
          from AWS, Azure, or GCP.
        </p>

        <div
          v-if="integrationWarning"
          class="border border-amber-300 bg-amber-50 text-amber-900 rounded-md p-3 mb-4 text-sm"
          data-testid="integration-warning"
        >
          <p class="font-semibold">Cloud integrations are still configured.</p>
          <p class="mt-1">
            {{ integrationWarning.message }}
          </p>
          <p v-if="integrationWarning.providers.length" class="mt-1">
            Providers: {{ integrationWarning.providers.join(', ') }}
          </p>
          <p class="mt-2 font-medium">Confirm again to continue.</p>
        </div>

        <div
          v-if="deleteErrorMessage"
          class="text-red-600 text-sm mb-3"
          data-testid="delete-project-error"
        >
          {{ deleteErrorMessage }}
        </div>

        <div class="flex justify-end gap-3">
          <button
            type="button"
            class="px-4 py-2 border rounded-md hover:bg-gray-100"
            :disabled="deleting"
            @click="closeDeleteModal"
          >
            Cancel
          </button>
          <button
            type="button"
            class="px-4 py-2 bg-red-600 text-white rounded-md hover:bg-red-700 disabled:opacity-60"
            data-testid="confirm-delete-project"
            :disabled="deleting"
            @click="deleteProject"
          >
            {{
              deleting
                ? 'Deleting...'
                : integrationWarning
                  ? 'Confirm Delete Project'
                  : 'Delete Project'
            }}
          </button>
        </div>
      </div>
    </div>
  </div>
</template>

<style scoped>
button {
  cursor: pointer;
}
</style>
