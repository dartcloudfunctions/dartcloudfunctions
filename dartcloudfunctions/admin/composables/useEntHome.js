import { ref, computed, nextTick, shallowRef, onMounted } from 'vue'
import EntSchedules from '../components/enterprise/EntSchedules.vue'
import EntLogs from '../components/enterprise/EntLogs.vue'
import FuncDetails from '../components/enterprise/actions/FuncDetails.vue'
import EntCreateFunc from '../components/enterprise/function-steps/FuncStepOne.vue'
import adminApi from '@/services/adminApi'

export function useEntHome() {
  // -------------------
  // Projects
  // -------------------
  const projects = ref([{ id: 1, name: 'Default' }])
  const currentProject = ref(projects.value[0])

  // -------------------
  // Functions
  // -------------------
  const functions = ref([]) // fetch from backend
  const fetchFunctions = async () => {
    try {
      const res = await adminApi.get('/api/v1/admin/functions')
      functions.value = res.data.data.map(f => ({
        id: f.id,
        name: f.name,
        createdAt: new Date(f.created_at).toLocaleString(),
        event: f.trigger_type || 'HTTP',
        status: f.status,
        lastChangedBy: {
          name: f.last_change_by || 'System',
          avatar: '/default-avatar.png'
        }
      }))
    } catch (err) {
      console.error('Failed to load functions:', err)
    }
  }

  onMounted(() => {
    fetchFunctions()
  })


  // -------------------
  // Pagination
  // -------------------
  const pageSize = 7
  const currentPage = ref(1)
  const totalPages = computed(() =>
    functions.value.length ? Math.ceil(functions.value.length / pageSize) : 1
  )
  const paginatedFunctions = computed(() => {
    const start = (currentPage.value - 1) * pageSize
    return functions.value.slice(start, start + pageSize)
  })
  const firstPage = () => (currentPage.value = 1)
  const prevPage = () => (currentPage.value = Math.max(1, currentPage.value - 1))
  const nextPage = () => (currentPage.value = Math.min(totalPages.value, currentPage.value + 1))
  const lastPage = () => (currentPage.value = totalPages.value)

  // -------------------
  // Dropdown Menu
  // -------------------
  const showDropdown = ref(null)
  const menuOptions = [
    { label: 'Schedules', action: 'Schedules' },
    { label: 'Logs', action: 'Logs' },
    { label: 'Redeploy function', action: 'Redeploy' },
    { label: 'Undeploy function', action: 'Undeploy' },
    { label: 'Function Details', action: 'Details' },
  ]
  const toggleDropdown = (id) => {
    showDropdown.value = showDropdown.value === id ? null : id
  }

  const activeComponent = shallowRef(null)
  const selectAction = (action) => {
    if (action === 'Schedules') activeComponent.value = EntSchedules
    else if (action === 'Logs') activeComponent.value = EntLogs
    else if (action === 'Details') activeComponent.value = FuncDetails
    showDropdown.value = null
  }

  // -------------------
  // Project Selection
  // -------------------
  const selectProject = async (project) => {
    currentProject.value = project
    currentPage.value = 1
  }

  // -------------------
  // Rename Project
  // -------------------
  const editingProjectName = ref(false)
  const newProjectName = ref('')
  const startEditing = () => {
    newProjectName.value = currentProject.value.name
    editingProjectName.value = true
    nextTick(() => document.getElementById('editProjInput')?.focus())
  }
  const saveProjectName = async () => {
    if (!newProjectName.value.trim()) return
    currentProject.value.name = newProjectName.value
    editingProjectName.value = false
    await updateProjectNameBackend(currentProject.value.id, newProjectName.value)
  }
  async function updateProjectNameBackend(projectId, name) {
    // replace with actual API call
    console.log(`Update project ${projectId} to "${name}"`)
  }

  // -------------------
  // Create New Project
  // -------------------
  const creatingProject = ref(false)
  const tempProjectName = ref('')
  const startCreatingProject = () => {
    creatingProject.value = true
    tempProjectName.value = ''
    nextTick(() => document.getElementById('newProjInput')?.focus())
  }
  const createProject = async () => {
    if (!tempProjectName.value.trim()) return
    const newProject = { id: Date.now(), name: tempProjectName.value }
    projects.value.push(newProject)
    currentProject.value = newProject
    creatingProject.value = false
  }

  // -------------------
  // Return all refs and methods
  // -------------------
  return {
    projects,
    currentProject,
    functions,
    pageSize,
    currentPage,
    totalPages,
    paginatedFunctions,
    firstPage,
    prevPage,
    nextPage,
    lastPage,
    showDropdown,
    menuOptions,
    toggleDropdown,
    activeComponent,
    selectAction,
    selectProject,
    editingProjectName,
    newProjectName,
    startEditing,
    saveProjectName,
    creatingProject,
    tempProjectName,
    startCreatingProject,
    createProject,
    EntCreateFunc,
  }
}
