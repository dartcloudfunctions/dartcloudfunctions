// src/composables/useProjects.js
import { ref, nextTick } from 'vue'

export function useProjects(initialProjects = [{ id: 1, name: 'Default' }]) {
  const projects = ref(initialProjects)
  const currentProject = ref(projects.value[0])

  // Rename project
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
    console.log(`Update project ${projectId} to "${name}"`)
  }

  // Create new project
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

  // Select project
  const selectProject = async (project) => {
    currentProject.value = project
  }

  return {
    projects,
    currentProject,
    editingProjectName,
    newProjectName,
    startEditing,
    saveProjectName,
    creatingProject,
    tempProjectName,
    startCreatingProject,
    createProject,
    selectProject,
  }
}
