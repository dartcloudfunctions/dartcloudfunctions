<script setup>
definePageMeta({
  middleware: () => {
    if (process.client) {
      const project = localStorage.getItem('project_created')
      if (project) {
        return navigateTo('/enterprise')
      }
    }
  }
})

/* =======================================================
   🧩 Imports
======================================================= */
import { ref, defineEmits, onMounted, watch, onUnmounted } from 'vue'
import { useRouter } from 'vue-router'
import { useApiV1BaseUrl } from '~/composables/useApiBaseUrl'
import {
  fetchCurrentTenantSummary,
  getTenantRequestHeaders,
  persistOrganizationName,
} from '~/composables/useTenantOrganization'

onMounted(() => {
  console.log('🟢 ProjectCreate MOUNTED')
})

onUnmounted(() => {
  console.log('🔴 ProjectCreate UNMOUNTED')
})

/* =======================================================
   ⚙️ Setup
======================================================= */
const router = useRouter()
const emit = defineEmits(['created'])

/* =======================================================
   📊 Reactive State
======================================================= */
const activeTab = ref('create') // 'create' | 'select'
const loading = ref(false)
const errorMessage = ref('')
const tenantLoading = ref(false)
const currentTenant = ref(null)

// Shared State
const organization = ref('')

// Create Mode State
const projectName = ref('')

// Select Mode State
const existingProjects = ref([])
const selectedProjectId = ref('')

const API_BASE = useApiV1BaseUrl()

const getResolvedOrganization = () => {
  if (!process.client) {
    return (
      currentTenant.value?.name?.toString().trim() ||
      currentTenant.value?.organization_name?.toString().trim() ||
      organization.value ||
      ''
    )
  }

  return (
    currentTenant.value?.name?.toString().trim() ||
    currentTenant.value?.organization_name?.toString().trim() ||
    organization.value ||
    ''
  )
}

const setOrganizationName = organizationName => {
  const normalizedName = organizationName?.trim() || ''
  if (!normalizedName) {
    return
  }

  organization.value = normalizedName
  persistOrganizationName(normalizedName)
}

const fetchProjectUsage = async (idToken) => {
  const orgName = getResolvedOrganization()
  if (!orgName) return null

  const response = await fetch(
    `${API_BASE}/projects-usage/${encodeURIComponent(orgName)}`,
    {
      method: 'GET',
      headers: getTenantRequestHeaders(idToken)
    }
  )

  if (!response.ok) {
    return null
  }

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

/* =======================================================
   🔄 Lifecycle & Watchers
======================================================= */



const hydrateOrganization = async () => {
  tenantLoading.value = true

  try {
    currentTenant.value = await fetchCurrentTenantSummary()
    const tenantName =
      currentTenant.value?.name?.toString().trim() ||
      currentTenant.value?.organization_name?.toString().trim() ||
      ''

    if (!tenantName) {
      throw new Error('Authenticated tenant is missing a name.')
    }

    setOrganizationName(tenantName)
  } catch (err) {
    console.error('Error loading tenant organization:', err)

    if (!organization.value) {
      errorMessage.value =
        'Unable to load your organization from the authenticated tenant. Please reload and try again.'
    }
  } finally {
    tenantLoading.value = false
  }
}

onMounted(() => {
  hydrateOrganization()
})

// 2. Watch for Tab changes to auto-fetch projects
watch(activeTab, (newTab) => {
  errorMessage.value = ''
  if (newTab === 'select' && getResolvedOrganization()) {
    fetchProjects()
  }
})

/* =======================================================
   🚀 Methods
======================================================= */

// --- A. GET Existing Projects ---
const fetchProjects = async () => {
  const orgName = getResolvedOrganization()
  if (!orgName) return
  
  const idToken = localStorage.getItem('idToken')
  loading.value = true
  errorMessage.value = ''
  existingProjects.value = [] // clear previous

  try {
    // 🔗 API: Get projects list using the URL structure you provided
    // NOTE: We use encodeURIComponent to handle spaces in names (e.g. "Wajeeha Tayyab's Organization")
    const url = `${API_BASE}/projects-list/${encodeURIComponent(orgName)}`
    
    const response = await fetch(url, {
      method: 'GET',
      headers: getTenantRequestHeaders(idToken)
    })

    if (!response.ok) {
        // If 404, it might mean organization doesn't exist yet
        if(response.status === 404) throw new Error('Organization not found.')
        throw new Error('Failed to fetch projects.')
    }
    
    const responseData = await response.json()
    
    // 🛡️ Data Handling: API might return { data: [...] } or just [...]
    // Adjust this check based on your exact response structure for the list
    const projects = Array.isArray(responseData) ? responseData : (responseData.data || responseData.projects || [])
    
    existingProjects.value = projects

  } catch (err) {
    console.error('Error fetching projects:', err)
    errorMessage.value = 'Could not find projects for this organization.'
  } finally {
    loading.value = false
  }
}

// --- B. Handle Create New Project ---
const handleCreate = async () => {
  const idToken = localStorage.getItem('idToken')

  if (!projectName.value) {
    errorMessage.value = 'Please fill in all required fields.'
    return
  }

  loading.value = true
  errorMessage.value = ''

  try {
    if (!idToken) {
      throw new Error('Authentication token not found.')
    }

    await hydrateOrganization()

    const resolvedOrganization = getResolvedOrganization()
    if (!resolvedOrganization) {
      throw new Error('Unable to load organization from the authenticated tenant.')
    }

    const usage = await fetchProjectUsage(idToken)
    if (usage && usage.canCreateMore === false) {
      errorMessage.value = buildProjectLimitMessage(usage)
      setTimeout(() => {
        activeTab.value = 'select'
        fetchProjects()
      }, 1500)
      return
    }

    const payload = {
      organization_name: resolvedOrganization,
      tenant_id: currentTenant.value?.id || '',
      project_name: projectName.value
    }

    const response = await fetch(`${API_BASE}/create-projects`, {
      method: 'POST',
      headers: getTenantRequestHeaders(idToken),
      body: JSON.stringify(payload)
    })

    if (!response.ok) {
      const errorData = await response.json().catch(() => null)

      if (response.status === 403) {
        errorMessage.value = errorData?.error?.message || 'Project limit reached. Switching to existing projects...'
        setTimeout(() => {
            activeTab.value = 'select' // Auto-switch tab
            fetchProjects() // Auto-fetch
        }, 1500)
        return
      }

      throw new Error(
        errorData?.error?.message ||
        errorData?.message ||
        `Failed to create project: ${response.status}`
      )
    }

    const responseData = await response.json()
    const projectToSave = responseData.data ? responseData.data : responseData
    
    // Proceed to save
    finalizeAndRedirect(projectToSave)

  } catch (err) {
    console.error('❌ Error creating project:', err)
    errorMessage.value = 'Failed to create project. ' + (err.message || '')
  } finally {
    loading.value = false
  }
}

// --- C. Handle Select Existing Project ---
const handleSelect = async () => {
  if (!selectedProjectId.value) return
  const idToken = localStorage.getItem('idToken')
  await hydrateOrganization()
  const resolvedOrganization = getResolvedOrganization()

  if (!resolvedOrganization) {
    errorMessage.value = 'We could not load your organization. Please refresh and try again.'
    return
  }
  
  loading.value = true
  
  // Find the full project object from our list
  const projectToSave = existingProjects.value.find(p => 
    (p.id && p.id === selectedProjectId.value) || 
    (p.uid && p.uid === selectedProjectId.value) ||
    (p.project_id && p.project_id === selectedProjectId.value)
  )

  if (!projectToSave) {
      errorMessage.value = "Selected project details not found."
      loading.value = false
      return
  }

  try {
      // 🔗 API: Set Default Project (PATCH)
      await fetch(`${API_BASE}/set-default-project`, {
          method: 'PATCH',
          headers: getTenantRequestHeaders(idToken),
          body: JSON.stringify({
              organization_name: resolvedOrganization,
              project_id: selectedProjectId.value
          })
      })
      
      // Even if PATCH fails, we usually still want to let the user in locally, 
      // but catching errors here helps debugging.
      console.log('✅ Default project set on backend')
      
      finalizeAndRedirect(projectToSave)

  } catch (err) {
      console.error('⚠️ Error setting default project:', err)
      // Proceed anyway
      finalizeAndRedirect(projectToSave)
  }
}

// --- D. Shared Helper: Save & Redirect ---
const finalizeAndRedirect = (project) => {
    const resolvedOrganization = project?.organization_name || getResolvedOrganization()

    // 1. Save Project
    localStorage.setItem('project_created', JSON.stringify(project))
    
    // 2. Save Organization
    persistOrganizationName(organization.value)

    emit('created', project)
    router.push('/enterprise')
    loading.value = false
}


</script>

<template>
  <div class="fixed inset-0 z-50 flex items-center justify-center bg-black/80">
    <div class="relative bg-white rounded-lg shadow-lg p-6 w-full max-w-md">
      
      <!-- Header -->
      <h2 class="text-xl font-bold text-center pb-2">
        🎉 Welcome To <span class="text-[#42489E]">Dartcloud Function!</span>
      </h2>

      <!-- Tabs -->
      <div class="flex border-b mb-4 mt-2">
        <button 
            @click="activeTab = 'create'"
            class="flex-1 pb-2 text-sm font-medium transition-colors border-b-2"
            :class="activeTab === 'create' ? 'border-[#42489E] text-[#42489E]' : 'border-transparent text-gray-500 hover:text-gray-700'"
        >
            Create New
        </button>
        <button 
            @click="activeTab = 'select'"
            class="flex-1 pb-2 text-sm font-medium transition-colors border-b-2"
            :class="activeTab === 'select' ? 'border-[#42489E] text-[#42489E]' : 'border-transparent text-gray-500 hover:text-gray-700'"
        >
            Select Existing
        </button>
      </div>

      <!-- SHARED: Organization Input (Needed for both) -->
      <div class="flex flex-col gap-1 mb-4">
          <label class="text-sm font-medium">
            Organization name <span class="text-red-500">*</span>
          </label>
          <p class="text-xs text-gray-500">
            Enterprise uses the organization from your authenticated tenant.
          </p>
          <div class="flex gap-2">
            <input
                v-model="organization"
                type="text"
                placeholder="Loading organization..."
                class="flex-1 border rounded-md px-3 py-2 bg-gray-50 text-gray-700 focus:outline-none"
                readonly
                :disabled="tenantLoading || !organization"
                @blur="activeTab === 'select' && fetchProjects()" 
            />
            <!-- Refresh Button for Select Mode -->
            <button 
                v-if="activeTab === 'select'"
                @click="fetchProjects"
                :disabled="tenantLoading || !organization"
                class="bg-gray-100 border px-3 rounded-md hover:bg-gray-200 disabled:cursor-not-allowed disabled:opacity-50"
                title="Reload Projects"
            >
                ↻
            </button>
          </div>
      </div>

      <!-- ================= CREATE MODE ================= -->
      <div v-if="activeTab === 'create'" class="flex flex-col gap-4">
        <div class="flex flex-col gap-1">
          <label class="text-sm font-medium">
            Project Name <span class="text-red-500">*</span>
          </label>
          <input
            v-model="projectName"
            type="text"
            placeholder="Enter project name"
            class="w-full border rounded-md px-3 py-2 focus:outline-none focus:ring-2 focus:ring-[#42489E]"
          />
        </div>

        <div v-if="errorMessage" class="text-red-500 text-sm">
            {{ errorMessage }}
        </div>

        <button
            @click="handleCreate"
            :disabled="tenantLoading || !organization || !projectName || loading"
            class="mt-2 w-full py-2 rounded-md font-medium transition"
            :class="tenantLoading || !organization || !projectName || loading
            ? 'bg-gray-300 text-gray-500 cursor-not-allowed'
            : 'bg-[#42489E] text-white hover:opacity-90'"
        >
            {{ tenantLoading ? 'Loading organization...' : loading ? 'Processing...' : 'Create' }}
        </button>
      </div>

      <!-- ================= SELECT MODE ================= -->
      <div v-else class="flex flex-col gap-4">
        <div class="flex flex-col gap-1">
          <label class="text-sm font-medium">
            Select Project <span class="text-red-500">*</span>
          </label>
          
          <select 
            v-model="selectedProjectId" 
            class="w-full border rounded-md px-3 py-2 focus:outline-none focus:ring-2 focus:ring-[#42489E] bg-white"
            :disabled="tenantLoading || loading || existingProjects.length === 0"
          >
            <option value="" disabled>-- Choose a project --</option>
            <!-- 
                 NOTE: Adjust :value and {{ }} based on your exact API response keys.
                 Common patterns: proj.id, proj.uid, proj.project_id 
            -->
            <option 
                v-for="proj in existingProjects" 
                :key="proj.id || proj.uid || proj.project_id" 
                :value="proj.id || proj.uid || proj.project_id"
            >
                {{ proj.project_name }}
            </option>
          </select>

          <!-- Helper Text -->
          <p v-if="existingProjects.length === 0 && !loading" class="text-xs text-gray-500 mt-1">
            <span v-if="organization">No projects found for this tenant yet. Create one to continue.</span>
            <span v-else>Waiting for the authenticated tenant organization.</span>
          </p>
        </div>

        <div v-if="errorMessage" class="text-red-500 text-sm">
            {{ errorMessage }}
        </div>

        <button
            @click="handleSelect"
            :disabled="tenantLoading || !selectedProjectId || loading"
            class="mt-2 w-full py-2 rounded-md font-medium transition"
            :class="tenantLoading || !selectedProjectId || loading
            ? 'bg-gray-300 text-gray-500 cursor-not-allowed'
            : 'bg-[#42489E] text-white hover:opacity-90'"
        >
            {{ tenantLoading ? 'Loading organization...' : loading ? 'Setting up...' : 'Enter Project' }}
        </button>
      </div>

    </div>
  </div>
</template>
