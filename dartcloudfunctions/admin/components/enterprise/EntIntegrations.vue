<script setup>
import { computed, onMounted, reactive, ref } from 'vue'
import { useApiBaseUrl } from '~/composables/useApiBaseUrl'

const stepIndex = ref(0)
const currentProject = ref(null)

const cloudStatus = reactive({
  GCP: { connected: false, details: null },
  AWS: { connected: false, details: null },
  Azure: { connected: false, details: null }
})

const showModal = ref(false)
const activeIntegration = ref('')

const gcpForm = reactive({
  gcpProjectId: '',
  serviceAccountEmail: '',
  workloadIdentityProjectNumber: '',
  workloadIdentityPool: '',
  workloadIdentityProvider: ''
})

const isSaving = ref(false)
const gcpError = ref('')

const toastVisible = ref(false)
const toastText = ref('')

const emit = defineEmits(['connected'])
const API_URL = useApiBaseUrl()

const projectId = computed(() => {
  return (
    currentProject.value?.id ||
    currentProject.value?.uid ||
    currentProject.value?.project_id ||
    currentProject.value?.projectId ||
    ''
  )
})

const projectLabel = computed(() => {
  return (
    currentProject.value?.project_name ||
    currentProject.value?.projectName ||
    currentProject.value?.name ||
    'Current Project'
  )
})

const isGcpFormValid = computed(() => {
  return (
    gcpForm.gcpProjectId?.trim() &&
    gcpForm.serviceAccountEmail?.trim() &&
    gcpForm.workloadIdentityProjectNumber?.trim() &&
    gcpForm.workloadIdentityPool?.trim() &&
    gcpForm.workloadIdentityProvider?.trim()
  )
})

const notify = (msg) => {
  toastText.value = msg
  toastVisible.value = true
  setTimeout(() => {
    toastVisible.value = false
  }, 3000)
}

const formatDetailLabel = (key) => {
  const labels = {
    serviceAccount: 'Service Account',
    projectId: 'Project ID',
    identityProjectNumber: 'Identity Host Project Number',
    workloadIdentityPool: 'Workload Identity Pool',
    workloadIdentityProvider: 'Workload Identity Provider',
    accountId: 'Account ID',
    subscriptionId: 'Subscription ID'
  }

  return labels[key] || key
}

const getAuthHeader = () => {
  if (!import.meta.client) return null

  const token = globalThis.localStorage.getItem('idToken')
  if (!token) return null

  return token.startsWith('Bearer ') ? token : `Bearer ${token}`
}

const parseErrorResponse = async (response, fallbackMessage) => {
  try {
    const raw = await response.text()
    if (!raw) return fallbackMessage

    try {
      const payload = JSON.parse(raw)
      return payload?.error || payload?.message || fallbackMessage
    } catch (_) {
      return raw
    }
  } catch (_) {
    return fallbackMessage
  }
}

const resetGcpForm = () => {
  gcpForm.gcpProjectId = ''
  gcpForm.serviceAccountEmail = ''
  gcpForm.workloadIdentityProjectNumber = ''
  gcpForm.workloadIdentityPool = ''
  gcpForm.workloadIdentityProvider = ''
  gcpError.value = ''
}

const resetCloudStatus = () => {
  cloudStatus.GCP = { connected: false, details: null }
  cloudStatus.AWS = { connected: false, details: null }
  cloudStatus.Azure = { connected: false, details: null }
  resetGcpForm()
}

const filterDetails = (details) => {
  return Object.fromEntries(
    Object.entries(details).filter(([, value]) => {
      return value !== null && value !== undefined && value !== ''
    })
  )
}

const buildIntegrationDetails = (providerKey, integration) => {
  const config = integration?.config || {}

  if (providerKey === 'GCP') {
    return filterDetails({
      serviceAccount:
        config.service_account_email || integration?.account_identifier || null,
      projectId: config.project_id || null,
      identityProjectNumber: config.workload_identity_project_number || null,
      workloadIdentityPool: config.workload_identity_pool || null,
      workloadIdentityProvider: config.workload_identity_provider || null
    })
  }

  if (providerKey === 'AWS') {
    return filterDetails({
      accountId: config.aws_account_id || integration?.account_identifier || null
    })
  }

  if (providerKey === 'Azure') {
    return filterDetails({
      subscriptionId:
        config.subscription_id || integration?.account_identifier || null
    })
  }

  return {}
}

const applyGcpIntegrationToForm = (integration) => {
  const config = integration?.config || {}

  gcpForm.gcpProjectId = config.project_id || gcpForm.gcpProjectId
  gcpForm.serviceAccountEmail =
    config.service_account_email ||
    integration?.account_identifier ||
    gcpForm.serviceAccountEmail
  gcpForm.workloadIdentityProjectNumber =
    config.workload_identity_project_number ||
    gcpForm.workloadIdentityProjectNumber
  gcpForm.workloadIdentityPool =
    config.workload_identity_pool || gcpForm.workloadIdentityPool
  gcpForm.workloadIdentityProvider =
    config.workload_identity_provider || gcpForm.workloadIdentityProvider
}

const buildCloudStatusSnapshot = () => {
  return JSON.parse(JSON.stringify(cloudStatus))
}

const loadProjectContext = () => {
  if (!import.meta.client) return

  try {
    const savedProject = globalThis.localStorage.getItem('project_created')
    if (!savedProject) return

    currentProject.value = JSON.parse(savedProject)
    stepIndex.value = 1
  } catch (error) {
    console.error('Failed to load admin project context', error)
  }
}

const fetchIntegrations = async () => {
  const authHeader = getAuthHeader()
  if (!authHeader || !projectId.value) return

  try {
    const response = await fetch(
      `${API_URL}/api/v1/projects/${projectId.value}/integrations`,
      {
        method: 'GET',
        headers: {
          Authorization: authHeader,
          'Content-Type': 'application/json'
        }
      }
    )

    if (!response.ok) return

    const payload = await response.json()
    const integrations = payload.integrations || []

    resetCloudStatus()

    integrations.forEach((integration) => {
      const provider = (integration.provider || '').toLowerCase()
      const key =
        provider === 'gcp'
          ? 'GCP'
          : provider === 'aws'
            ? 'AWS'
            : provider === 'azure'
              ? 'Azure'
              : null

      if (!key) return

      if (key === 'GCP') {
        applyGcpIntegrationToForm(integration)
      }

      if (integration.status === 'connected') {
        cloudStatus[key].connected = true
        cloudStatus[key].details = buildIntegrationDetails(key, integration)
      }
    })

    if (Object.values(cloudStatus).some((status) => status.connected)) {
      emit('connected', buildCloudStatusSnapshot())
    }
  } catch (error) {
    console.error('Failed to fetch admin integrations', error)
  }
}

const nextStep = () => {
  if (!projectId.value) {
    notify('Create or select a project before connecting a cloud provider.')
    return
  }

  stepIndex.value++
}

const handleCloudConnect = (provider) => {
  if (provider === 'GCP') {
    gcpError.value = ''
    stepIndex.value = 2
    return
  }

  cloudStatus[provider].connected = true
  notify(`${provider} connected successfully!`)
  emit('connected', buildCloudStatusSnapshot())
}

const openModal = (type) => {
  activeIntegration.value = type
  showModal.value = true
}

const proceedIntegration = () => {
  showModal.value = false
  stepIndex.value = 4

  if (activeIntegration.value === 'OAuth2') {
    gcpError.value =
      'Use Workload Identity here. OAuth2 is not wired in the admin onboarding flow.'
  } else {
    gcpError.value = ''
  }
}

const buildGcpPayload = () => {
  return {
    gcpProjectId: gcpForm.gcpProjectId.trim(),
    serviceAccountEmail: gcpForm.serviceAccountEmail.trim(),
    workloadIdentityProjectNumber:
      gcpForm.workloadIdentityProjectNumber.trim(),
    workloadIdentityPool: gcpForm.workloadIdentityPool.trim(),
    workloadIdentityProvider: gcpForm.workloadIdentityProvider.trim()
  }
}

const saveGCPSetup = async ({ quiet = false } = {}) => {
  const authHeader = getAuthHeader()
  if (!authHeader) {
    gcpError.value = 'You must be logged in to save the GCP setup.'
    return false
  }

  if (!projectId.value) {
    gcpError.value = 'Project context is missing. Reopen the onboarding flow.'
    return false
  }

  if (!isGcpFormValid.value) {
    gcpError.value =
      'Enter the project ID, service account email, and workload identity values.'
    return false
  }

  isSaving.value = true
  gcpError.value = ''

  try {
    const response = await fetch(
      `${API_URL}/api/v1/projects/${projectId.value}/integrations/gcp/wif/connect`,
      {
        method: 'POST',
        headers: {
          Authorization: authHeader,
          'Content-Type': 'application/json'
        },
        body: JSON.stringify(buildGcpPayload())
      }
    )

    if (!response.ok) {
      throw new Error(
        await parseErrorResponse(response, 'Failed to save GCP setup.')
      )
    }

    const payload = await response.json()
    applyGcpIntegrationToForm(payload.integration)
    cloudStatus.GCP.connected = false
    cloudStatus.GCP.details = null

    if (!quiet) {
      notify('GCP setup saved. Verify the connection to complete onboarding.')
    }

    return true
  } catch (error) {
    console.error(error)
    gcpError.value = error.message || 'Failed to save GCP setup.'
    if (!quiet) notify(gcpError.value)
    return false
  } finally {
    isSaving.value = false
  }
}

const verifyGCPConnection = async () => {
  const saved = await saveGCPSetup({ quiet: true })
  if (!saved) return

  const authHeader = getAuthHeader()
  if (!authHeader) {
    gcpError.value = 'You must be logged in to verify the GCP connection.'
    return
  }

  isSaving.value = true
  gcpError.value = ''

  try {
    const response = await fetch(
      `${API_URL}/api/v1/projects/${projectId.value}/integrations/gcp/wif/verify`,
      {
        method: 'POST',
        headers: {
          Authorization: authHeader,
          'Content-Type': 'application/json'
        },
        body: JSON.stringify(buildGcpPayload())
      }
    )

    if (!response.ok) {
      throw new Error(
        await parseErrorResponse(response, 'Failed to verify GCP connection.')
      )
    }

    const payload = await response.json()
    applyGcpIntegrationToForm(payload.integration)
    cloudStatus.GCP.connected = true
    cloudStatus.GCP.details = buildIntegrationDetails('GCP', payload.integration)

    notify('GCP connected successfully!')
    stepIndex.value = 1
    emit('connected', buildCloudStatusSnapshot())
  } catch (error) {
    console.error(error)
    gcpError.value = error.message || 'Failed to verify GCP connection.'
    notify(gcpError.value)
  } finally {
    isSaving.value = false
  }
}

const removeCloud = async (provider) => {
  if (provider !== 'GCP') {
    cloudStatus[provider].connected = false
    cloudStatus[provider].details = null
    notify(`${provider} disconnected!`)
    return
  }

  const authHeader = getAuthHeader()
  if (!authHeader || !projectId.value) {
    gcpError.value = 'Project context is missing. Reopen the onboarding flow.'
    return
  }

  isSaving.value = true
  gcpError.value = ''

  try {
    const response = await fetch(
      `${API_URL}/api/v1/projects/${projectId.value}/integrations/gcp`,
      {
        method: 'DELETE',
        headers: {
          Authorization: authHeader,
          'Content-Type': 'application/json'
        }
      }
    )

    if (!response.ok) {
      throw new Error(
        await parseErrorResponse(response, 'Failed to disconnect GCP.')
      )
    }

    await fetchIntegrations()
    stepIndex.value = 1
    notify('GCP disconnected successfully!')
  } catch (error) {
    console.error(error)
    gcpError.value = error.message || 'Failed to disconnect GCP.'
    notify(gcpError.value)
  } finally {
    isSaving.value = false
  }
}

onMounted(async () => {
  loadProjectContext()

  if (projectId.value) {
    await fetchIntegrations()
  }
})
</script>

<template>
  <div class="pt-64">
    <transition name="fade">
      <div
        v-if="toastVisible"
        :class="{
          'bg-green-600':
            !toastText.toLowerCase().includes('failed') &&
            !toastText.toLowerCase().includes('error'),
          'bg-red-600':
            toastText.toLowerCase().includes('failed') ||
            toastText.toLowerCase().includes('error')
        }"
        class="fixed top-4 right-4 text-white px-4 py-2 rounded shadow-md z-50"
      >
        {{ toastText }}
      </div>
    </transition>

    <div v-if="stepIndex === 0" class="p-6 border rounded-lg shadow-md max-w-lg mx-auto">
      <h2 class="text-xl font-semibold mb-2">Project</h2>
      <p class="text-gray-600 mb-4">
        {{
          projectId
            ? `Use ${projectLabel} for cloud onboarding.`
            : 'Create or select a project before connecting a cloud provider.'
        }}
      </p>

      <button
        @click="nextStep"
        :disabled="!projectId"
        class="bg-blue-600 disabled:opacity-50 disabled:cursor-not-allowed text-white px-4 py-2 rounded"
      >
        Continue
      </button>
    </div>

    <div v-else-if="stepIndex === 1" class="grid grid-cols-1 md:grid-cols-3 gap-4 max-w-4xl mx-auto">
      <div
        v-for="(data, key) in cloudStatus"
        :key="key"
        class="border rounded-lg shadow-md p-4 flex flex-col items-center"
      >
        <img :src="`/${key.toLowerCase()}.png`" :alt="`${key} Logo`" class="h-12 mb-2" />
        <h3 class="text-lg font-semibold mb-2">{{ key }}</h3>

        <p :class="data.connected ? 'text-green-600' : 'text-red-500'" class="font-medium mb-2">
          {{ data.connected ? 'Connected' : 'Not Connected' }}
        </p>

        <div
          v-if="data.connected && data.details && Object.keys(data.details).length"
          class="w-full text-left text-sm bg-gray-50 border rounded p-2 mb-3"
        >
          <p v-for="(value, detailKey) in data.details" :key="detailKey">
            <strong>{{ formatDetailLabel(detailKey) }}:</strong> {{ value }}
          </p>
        </div>

        <div class="mt-auto">
          <button
            v-if="!data.connected"
            @click="handleCloudConnect(key)"
            class="bg-blue-600 text-white px-3 py-1 rounded"
          >
            Connect
          </button>
          <button
            v-else
            @click="removeCloud(key)"
            class="bg-red-500 text-white px-3 py-1 rounded"
          >
            Disconnect
          </button>
        </div>
      </div>
    </div>

    <div v-else-if="stepIndex === 2" class="p-6 border rounded-lg shadow-md max-w-lg mx-auto">
      <h2 class="text-xl font-semibold mb-4">GCP Integration</h2>
      <ul class="list-disc pl-5 mb-4 text-gray-700">
        <li>Deploy serverless functions</li>
        <li>Manage customer-owned cloud resources</li>
        <li>Use customer-scoped Workload Identity Federation</li>
      </ul>
      <button @click="stepIndex = 3" class="bg-blue-600 text-white px-4 py-2 rounded">
        Continue
      </button>
    </div>

    <div v-else-if="stepIndex === 3" class="p-6 border rounded-lg shadow-md max-w-lg mx-auto">
      <h2 class="text-xl font-semibold mb-4">Choose Integration Method</h2>
      <div class="flex flex-col gap-3">
        <button @click="openModal('OAuth2')" class="bg-gray-800 text-white px-4 py-2 rounded">
          OAuth2 Consent Flow
        </button>
        <button @click="openModal('Workload Identity')" class="bg-blue-600 text-white px-4 py-2 rounded">
          Workload Identity
        </button>
      </div>
    </div>

    <div v-else-if="stepIndex === 4" class="p-6 border rounded-lg shadow-md max-w-lg mx-auto">
      <h2 class="text-xl font-semibold mb-4">GCP Workload Identity</h2>
      <p class="text-sm text-gray-600 mb-4">
        Enter the customer GCP project, the customer service account, and the
        workload identity provider values from the customer account.
      </p>

      <div class="bg-blue-50 border border-blue-200 rounded-md p-3 text-sm text-blue-700 mb-4">
        DCF will exchange its pod identity against the customer-owned provider
        and then impersonate the customer service account at runtime.
      </div>

      <div class="space-y-3">
        <input
          v-model="gcpForm.gcpProjectId"
          type="text"
          placeholder="Customer GCP Project ID"
          class="w-full border rounded p-2"
        />
        <input
          v-model="gcpForm.serviceAccountEmail"
          type="text"
          placeholder="Customer Service Account Email"
          class="w-full border rounded p-2"
        />
        <input
          v-model="gcpForm.workloadIdentityProjectNumber"
          type="text"
          placeholder="Identity Host Project Number"
          class="w-full border rounded p-2"
        />
        <input
          v-model="gcpForm.workloadIdentityPool"
          type="text"
          placeholder="Workload Identity Pool ID"
          class="w-full border rounded p-2"
        />
        <input
          v-model="gcpForm.workloadIdentityProvider"
          type="text"
          placeholder="Workload Identity Provider ID"
          class="w-full border rounded p-2"
        />
      </div>

      <div class="flex justify-between gap-3 mt-6">
        <button @click="stepIndex = 3" class="border border-gray-300 px-4 py-2 rounded text-gray-700">
          Back
        </button>

        <div class="flex gap-3">
          <button
            @click="saveGCPSetup"
            :disabled="isSaving || !isGcpFormValid"
            class="border border-blue-600 text-blue-600 px-4 py-2 rounded disabled:opacity-50"
          >
            {{ isSaving ? 'Saving...' : 'Save Setup' }}
          </button>
          <button
            @click="verifyGCPConnection"
            :disabled="isSaving || !isGcpFormValid"
            class="bg-blue-600 text-white px-4 py-2 rounded disabled:opacity-50"
          >
            {{ isSaving ? 'Verifying...' : 'Verify Connection' }}
          </button>
        </div>
      </div>

      <p v-if="gcpError" class="text-sm text-red-600 mt-3">
        {{ gcpError }}
      </p>
    </div>

    <div v-if="showModal" class="fixed inset-0 flex items-center justify-center bg-black bg-opacity-50 z-40">
      <div class="bg-white p-6 rounded-lg shadow-md max-w-md w-full">
        <h2 class="text-lg font-semibold mb-3">{{ activeIntegration }} Instructions</h2>
        <p class="mb-4">
          {{
            activeIntegration === 'OAuth2'
              ? 'Use Workload Identity for this onboarding path. The next screen collects the customer-owned GCP federation values.'
              : 'Continue to the Workload Identity form and enter the customer project, service account, and provider values.'
          }}
        </p>
        <div class="flex justify-end">
          <button @click="proceedIntegration" class="bg-blue-600 text-white px-3 py-1 rounded">
            Continue to Config
          </button>
        </div>
      </div>
    </div>
  </div>
</template>

<style scoped>
.fade-enter-active,
.fade-leave-active {
  transition: opacity 0.3s;
}

.fade-enter-from,
.fade-leave-to {
  opacity: 0;
}
</style>
