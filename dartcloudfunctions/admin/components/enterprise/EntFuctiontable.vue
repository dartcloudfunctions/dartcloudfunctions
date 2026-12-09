<script setup>
import { ref, onMounted, watch } from 'vue'
import axios from 'axios'
import { useApiV1BaseUrl } from '~/composables/useApiBaseUrl'

// Components
import SettingsPlan from '../shared/SettingsPlan.vue'
import ProjectDropdown from '../shared/ProjectDropdown.vue'
import EntFuncs from '../components/enterprise/function-steps/FuncStepOne.vue'

// --- State ---
const functionsList = ref([])
const loading = ref(false)
const errorMessage = ref('')
const idToken = localStorage.getItem('idToken')

// UI control
const activeView = ref('list') // "list" | "create" | "plan"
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

// --- Fetch Functions ---
const fetchFunctions = async () => {
  console.log("🔥 fetchFunctions CALLED");
  loading.value = true
  errorMessage.value = ''

  try {
    const response = await axios.get(
      `${useApiV1BaseUrl()}/admin/functions`,
      {
        headers: {
          Authorization: `Bearer ${idToken}`,
        },
      }
    )

    console.log("RAW API DATA:", response.data.data)

    functionsList.value = response.data.data.map(f => ({
      id: f.id,
      name: f.name,
      description: f.description,
      createdAt: new Date(f.created_at).toLocaleString(),
      status: f.status,
      lastChangedBy: {
        name: f.last_change_by || 'System',
        avatar: '/default-avatar.png'
      }
    }))
  } catch (err) {
    console.error("Fetch functions error:", err)
    errorMessage.value = 'Failed to load functions.'
  } finally {
    loading.value = false
  }
}



const loadProject = () => {
    const projectData = localStorage.getItem('project_created')
    const orgData = localStorage.getItem('organization_name')

    if (projectData) {
        try {
            const parsed = JSON.parse(projectData)
            selectedProject.value = parsed
            organization.value = parsed.organization_name || orgData || ''
        } catch (e) {
            console.error('Error parsing project data:', e)
        }
    } else if (orgData) {
        organization.value = orgData
    }
}



// --- Watch selected project ---
watch(selectedProject, (newProject) => {
    if (newProject) fetchFunctions()
})

// --- Dropdown Actions ---
const toggleDropdown = (index) => {
    showDropdown.value = showDropdown.value === index ? null : index
}

const selectAction = (action) => {
    console.log('Selected action:', action)
    showDropdown.value = null
}

// --- View Switch Functions ---
const openCreateFunction = () => {
    activeView.value = 'create'
}

const openPlanView = () => {
    activeView.value = 'plan'
}

const backToList = () => {
    activeView.value = 'list'
    fetchFunctions()
}

// --- On Mounted ---
onMounted(() => {
    const savedProject = JSON.parse(localStorage.getItem('project_created') || null)
    if (savedProject) {
        selectedProject.value = savedProject
        fetchFunctions()
    }

    loadProject()
})

// --- Handle project selection ---
const onProjectSelected = (proj) => {
    selectedProject.value = proj
    localStorage.setItem('project_created', JSON.stringify(proj))
    fetchFunctions()
}
</script>

<template>
    <div class=" p-12 rounded-lg min-w-[320px] max-w-full mt-10">


        <!-- ✅ Create Function View -->
        <EntFuncs v-if="activeView === 'create'" @back="backToList" />

        <!-- ✅ Plan Upgrade View -->
        <SettingsPlan v-else-if="activeView === 'plan'" @back="backToList" />

        <!-- ✅ Function List View -->
        <div v-else>


            <!-- Project Dropdown -->


            <!-- Tabs + Create -->
            <div class="flex justify-between items-center mb-6 mt-4">

                <button @click="openCreateFunction" class="px-12 py-2 bg-[#42489E] text-white rounded-lg gap-2">
                    Create Function
                </button>
                <div class="flex gap-4">
                    <ProjectDropdown @selected="onProjectSelected" />
                </div>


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
                                {{ func.lastChangedBy.name[0].toUpperCase() }}
                            </span>
                        </div>
                        <div class="text-[#42489E] whitespace-nowrap overflow-hidden text-ellipsis">
                            {{ func.lastChangedBy.name }}
                        </div>
                    </div>

                    <div>{{ func.createdAt }}</div>
                    <div>{{ func.description }}</div>

                    <div class="flex items-center gap-2">
                        <span
                            class="bg-[#019270] text-white rounded-full md:text-[14px] sm:px-10 sm:py-2 px-2 py-0.5 truncate">
                            {{ func.status }}
                        </span>
                    </div>

                    <div class="relative">
                        <button @click="toggleDropdown(index)" class="flex items-center">
                            <img src="/icons/dot-three.svg" alt="dots" class="w-6 h-6" />
                        </button>
                    </div>
                </div>

            </div>

            <!-- Upgrade Plan Section -->
            <div class="pt-24"></div>

        </div>
    </div>
</template>
