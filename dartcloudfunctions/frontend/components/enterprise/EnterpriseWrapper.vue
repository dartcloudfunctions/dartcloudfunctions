<script setup>
import { ref, onMounted } from 'vue'
import ProjectCreate from '../shared/projectCreate.vue'
import { fetchCurrentTenantSummary } from '~/composables/useTenantOrganization'

const showProjectCreate = ref(false)
const initializing = ref(true)

const hasStoredProject = () => {
  const projectData = localStorage.getItem('project_created')
  if (!projectData) {
    return false
  }

  try {
    const parsed = JSON.parse(projectData)
    const project = parsed?.data || parsed
    return Boolean(project?.id)
  } catch (error) {
    console.warn('Failed to parse stored project:', error)
    return false
  }
}

const handleProjectCreated = (data) => {
  localStorage.setItem('project_created', JSON.stringify(data))
  showProjectCreate.value = false
}

onMounted(async () => {
  try {
    await fetchCurrentTenantSummary()
  } catch (error) {
    console.warn('Failed to hydrate enterprise tenant context:', error)
  } finally {
    showProjectCreate.value = !hasStoredProject()
    initializing.value = false
  }
})
</script>

<template>
  <ProjectCreate
    v-if="!initializing && showProjectCreate"
    @created="handleProjectCreated"
  />

  <div v-else-if="!initializing">
    <slot />
  </div>
</template>
