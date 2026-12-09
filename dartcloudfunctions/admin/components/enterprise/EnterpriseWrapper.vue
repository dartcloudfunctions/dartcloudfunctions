<script setup>
import { ref, onMounted } from 'vue'
import ProjectCreate from '../shared/projectCreate.vue'
import IntegrationWizard from './EntIntegrations.vue'
import EnterpriseView from '../../pages/enterprise.vue'

const showProjectCreate = ref(true)
const showIntegrationWizard = ref(false)
const cloudConnected = ref(false)

onMounted(() => {
  const project = globalThis.localStorage.getItem('project_created')
  const integration = globalThis.localStorage.getItem('cloud_connected')

  if (project && integration) {
    showProjectCreate.value = false
    showIntegrationWizard.value = false
    cloudConnected.value = true
  } else if (project) {
    showProjectCreate.value = false
    showIntegrationWizard.value = true
  }
})

const handleProjectCreated = (data) => {
  // Save project info
  globalThis.localStorage.setItem('project_created', JSON.stringify(data))
  showProjectCreate.value = false
  showIntegrationWizard.value = true
}

const handleCloudConnected = (data) => {
  // Save connected cloud info
  globalThis.localStorage.setItem('cloud_connected', JSON.stringify(data))
  showIntegrationWizard.value = false
  cloudConnected.value = true
}
</script>

<template>
  <!-- Step 1: Create Project -->
  <ProjectCreate
    v-if="showProjectCreate"
    @created="handleProjectCreated"
  />

 
 <!-- Step 2: Cloud Integration Wizard -->
  <IntegrationWizard
    v-else-if="showIntegrationWizard"
    @connected="handleCloudConnected"
  />

  <!-- Step 3: Enterprise App -->
  <EnterpriseView
    v-else-if="cloudConnected"
  />
</template>
