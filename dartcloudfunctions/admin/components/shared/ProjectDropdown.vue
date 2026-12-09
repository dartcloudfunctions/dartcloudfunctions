<script setup>
/* =======================================================
 🧩 Imports
======================================================= */
import { ref, onMounted, defineProps, defineEmits, watch } from 'vue'
import { v4 as uuidv4 } from 'uuid'
import { useApiV1BaseUrl } from '~/composables/useApiBaseUrl'

/* =======================================================
  ⚛️ Props
======================================================= */
const props = defineProps({
  initialProject: {
    type: Object,
    default: null
  }
})

/* =======================================================
 ⚙️ Emits
======================================================= */
const emit = defineEmits(['selected'])

/* =======================================================
 📊 Reactive State
======================================================= */
const projects = ref([])
const currentProject = ref(null)
const showDropdown = ref(false)
const showModal = ref(false)
const loading = ref(false)
const errorMessage = ref('')
const projectName = ref('')

const API_BASE = useApiV1BaseUrl()
const idToken = localStorage.getItem('idToken')

/* =======================================================
 🛠 Helper: Get Organization Name
======================================================= */
// Checks both keys to ensure we find the organization
const getOrgName = () => {
  return localStorage.getItem('current_organization') || 
         localStorage.getItem('organization_name') || 
         ''
}

/* =======================================================
 🔄 Load Projects & Auto Select
======================================================= */
const loadProjects = async () => {
  const orgName = getOrgName()
  
  if (!orgName) {
    console.warn("⚠️ No organization name found in localStorage. Cannot load projects.")
    return
  }

  loading.value = true
  errorMessage.value = ''

  try {
    const res = await fetch(`${API_BASE}/projects-list/${orgName}`, {
      headers: { Authorization: `Bearer ${idToken}` }
    })

    if (!res.ok) throw new Error(`Failed to fetch projects: ${res.status}`)
    
    const responseData = await res.json()
    
    // ✅ FIX: Access the .data property from the API response
    // The API returns { status: "success", data: [...] }
    projects.value = responseData.data || [] 
    
    console.log("Projects loaded:", projects.value)

    // ✅ AUTO-SELECT LOGIC
    // If no project is selected yet, and we have projects, select the first one.
    if (!currentProject.value && projects.value.length > 0) {
      console.log("Auto-selecting first project:", projects.value[0])
      selectProject(projects.value[0])
    }
    
  } catch (err) {
    console.error(err)
    errorMessage.value = 'Failed to load projects.'
  } finally {
    loading.value = false
  }
}

/* =======================================================
  Lifecycle/Watches
======================================================= */
// Watch for props from Parent (LocalStorage load)
watch(() => props.initialProject, (newProject) => {
    if (newProject && newProject.project_name) {
        currentProject.value = newProject
        // We don't emit here, just update UI to match parent
    }
}, { immediate: true })

onMounted(() => {
  loadProjects()
})

/* =======================================================
 📂 Dropdown Controls
======================================================= */
const toggleDropdown = () => {
  showDropdown.value = !showDropdown.value
}

const selectProject = (proj) => {
  currentProject.value = proj
  // Save to LocalStorage immediately so it sticks
  localStorage.setItem('project_created', JSON.stringify(proj)) 
  emit('selected', proj)
  showDropdown.value = false
}

/* =======================================================
 🪟 Modal Controls
======================================================= */
const openCreateProject = () => {
  showModal.value = true
  projectName.value = ''
  errorMessage.value = ''
}

const closeModal = () => {
  showModal.value = false
  errorMessage.value = ''
}

/* =======================================================
 🏗️ Create Project
======================================================= */
const createProject = async () => {
  if (!projectName.value.trim()) {
    errorMessage.value = '⚠️ Project name cannot be empty.'
    return
  }

  loading.value = true
  errorMessage.value = ''

  const payload = {
    uid: uuidv4(),
    organization_name: getOrgName(),
    project_name: projectName.value
  }

  try {
    const res = await fetch(`${API_BASE}/create-projects`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${idToken}`
      },
      body: JSON.stringify(payload)
    })

    if (!res.ok) throw new Error(`Failed to create project: ${res.status}`)

    const responseData = await res.json()
    
    // ✅ FIX: Ensure we get the actual project object if it's wrapped
    const newProject = responseData.data ? responseData.data : responseData

    projects.value.push(newProject)
    
    // Auto select the newly created project
    selectProject(newProject)
    
    closeModal()
  } catch (err) {
    console.error(err)
    errorMessage.value = 'Failed to create project.'
  } finally {
    loading.value = false
  }
}
</script>

<template>
 <div class="relative">
    <button
      @click="toggleDropdown"
      class="w-64 h-12 text-left bg-white border border-gray-300 rounded-lg px-6 py-3 shadow-sm flex justify-between items-center"
    >
      <!-- Safe check for project name -->
      <span class="truncate font-medium">{{ currentProject?.project_name || 'Select Project' }}</span>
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
          class="mb-3 border-b pb-2 cursor-pointer hover:bg-gray-100 p-2 rounded-md"
          @click="selectProject(proj)"
        >
          <span class="text-lg font-medium text-gray-700">{{ proj.project_name }}</span>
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

    <!-- Modal -->
    <div v-if="showModal" class="fixed inset-0 bg-black bg-opacity-50 flex justify-center items-center z-50">
      <div class="bg-white p-6 rounded-xl shadow-lg w-96 relative">
        <h2 class="text-xl font-bold mb-4 text-center">Create New Project</h2>
        <div class="mb-4">
          <label class="text-gray-700 text-sm">Project Name</label>
          <input type="text" v-model="projectName" placeholder="Enter project name" class="w-full border border-gray-300 rounded-md p-2 mt-1" />
        </div>
        <div v-if="errorMessage" class="text-red-500 text-sm mb-2">{{ errorMessage }}</div>
        <div class="flex justify-end gap-3 mt-4">
          <button class="px-4 py-2 border rounded-md hover:bg-gray-100" @click="closeModal">Cancel</button>
          <button class="px-4 py-2 bg-[#42489E] text-white rounded-md hover:opacity-90 transition" @click="createProject" :disabled="loading">
            {{ loading ? 'Creating...' : 'Create Project' }}
          </button>
        </div>
      </div>
    </div>
 </div>
</template>

<style scoped>
button { cursor: pointer; }
</style>
