<script setup>
import axios from 'axios'
import { ref, onBeforeUnmount, onMounted, watch } from 'vue'
import { useDeploymentApiV1BaseUrl } from '~/composables/useApiBaseUrl'
import {
  hydrateFunctionArtifactsFromDeployment,
  resolveFunctionArtifactFiles,
  validateFunctionArtifactFiles
} from '~/utils/functionDeployment'
import {
  createDeploymentProgressKey,
  getDeploymentFailureMessage,
  getDeploymentMonitoringMessage,
  getDeploymentPollingDelayMs,
  getDeploymentEventType,
  getLatestDeploymentEvent,
  hasDeploymentMonitoringTimedOut,
  isDeploymentTerminalEventType,
  isDeploymentTerminalStatus
} from '~/utils/deploymentMonitoring'
import {
  buildAwsDeploymentTarget,
  isCompleteAwsDeploymentConfig
} from '~/utils/awsDeploymentConfig'
import { filterAllowedProviders, providerLabel } from '~/utils/providerEntitlements'

const props = defineProps({
  functionData: Object
})

defineEmits(['back'])

const deploying = ref(false)
const deploymentId = ref(null)
const error = ref('')

// Provider connection state for deploy flow
const providerOptions = ref([])
const selectedProvider = ref('')
const showProviderModal = ref(false)

const deploymentStatus = ref('')
const deploymentStatusMessage = ref('')
const deploymentEvents = ref([])
const resolvedArtifacts = ref(resolveFunctionArtifactFiles(props.functionData, { preferStored: true }))

let pollTimer = null

const getIdToken = () => localStorage.getItem('idToken')
const getSelectedProject = () =>
  JSON.parse(localStorage.getItem('project_created') || 'null')


const fetchConnectedProviders = async () => {
  const base = useDeploymentApiV1BaseUrl()

  const selectedProject = getSelectedProject()

  const idToken = getIdToken()

  const res = await axios.get(
    `${base}/projects/${selectedProject.id}/integrations`,
    {
      headers: { Authorization: `Bearer ${idToken}` }
    }
  )

  return filterAllowedProviders(
    (res.data?.integrations || [])
      .filter(i => i.status === 'connected')
      .map(i => i.provider)
  )
}

const handleDeployClick = async () => {
  try {
    const idToken = getIdToken()

    if (!idToken) {
      error.value = "Session expired. Please login again."
      return
    }

    const providers = await fetchConnectedProviders()

    if (!providers.length) {
      error.value = "No connected provider found"
      return
    }

    if (providers.length === 1) {
      selectedProvider.value = providers[0]
      deployFunction()
      return
    }

    providerOptions.value = providers
    showProviderModal.value = true

  } catch (err) {
    error.value = err.message || "Failed to fetch providers"
  }
}

const validateDeploymentReady = async () => {
  const idToken = getIdToken()
  const selectedProject = getSelectedProject()

  const base = useDeploymentApiV1BaseUrl()

  const res = await axios.get(
    `${base}/projects/${selectedProject.id}/integrations`,
    {
      headers: {
        Authorization: `Bearer ${idToken}`
      }
    }
  )

  const integrations = res.data?.integrations || []

  const connectedProviders = filterAllowedProviders(
    integrations
      .filter(i => i.status === 'connected')
      .map(i => i.provider)
  )

  if (!connectedProviders.length) {
    throw new Error('Please connect a cloud provider in Integrations before deploying')
  }

  return connectedProviders[0]
}

const syncResolvedArtifacts = async () => {
  resolvedArtifacts.value = resolveFunctionArtifactFiles(props.functionData, { preferStored: true })

  if (
    resolvedArtifacts.value.code &&
    resolvedArtifacts.value.docker &&
    resolvedArtifacts.value.yaml
  ) {
    return
  }

  const selectedProject = getSelectedProject()
  const idToken = getIdToken()
  const deploymentId = props.functionData?.latest_deployment_id

  if (!props.functionData?.id || !selectedProject?.id || !deploymentId || !idToken) {
    return
  }

  try {
    await hydrateFunctionArtifactsFromDeployment({
      apiBaseUrl: useDeploymentApiV1BaseUrl(),
      projectId: selectedProject.id,
      deploymentId,
      functionId: props.functionData.id,
      idToken
    })
    resolvedArtifacts.value = resolveFunctionArtifactFiles(props.functionData, { preferStored: true })
  } catch (err) {
    console.warn('Failed to hydrate function artifacts for details view:', err)
  }
}
//
const deployFunction = async () => {
  try {
    deploying.value = true
    error.value = ''

    const idToken = getIdToken()
    const selectedProject = getSelectedProject()

    if (!props.functionData?.id || !selectedProject?.id) {
      throw new Error('Missing function or project')
    }

    if (!idToken) {
      throw new Error('Not authenticated')
    }

    await syncResolvedArtifacts()

    const { code, docker, yaml } = resolvedArtifacts.value
    const artifactError = validateFunctionArtifactFiles({ code, docker, yaml })

    if (artifactError) {
      throw new Error(artifactError)
    }

    const base = useDeploymentApiV1BaseUrl()
    const fnId = props.functionData.id

    const clientRequestId = `deploy-${Date.now()}-${fnId}`

    const provider = selectedProvider.value

    // ✅ FETCH CONFIG HERE
    let config

    if (provider === 'gcp') {
      config = await getGcpConfig()

      if (!config?.runtimeTarget) {
        throw new Error('GCP runtime target not configured')
      }

    } else if (provider === 'aws') {
      config = await getAwsConfig()

      if (!isCompleteAwsDeploymentConfig(config)) {
        throw new Error('AWS deployment configuration is incomplete')
      }

    } else if (provider === 'azure') {
      config = {}

    } else {
      throw new Error(`Unsupported provider: ${provider}`)
    }

    let target = {}

    if (provider === 'gcp') {
      target = {
        runtimeTarget: config.runtimeTarget,
        region: config.region,
        artifactRepository: config.artifactRepository,
        namespace: config.namespace || 'default',
        deploymentName: `dcf-${fnId}`,
        containerName: config.bucketName
      }
    } else if (provider === 'aws') {
      target = buildAwsDeploymentTarget(config)
    }
    const body = {
      functionId: fnId,
      provider,
      clientRequestId,
      artifactFiles: {
        code_file: code,
        docker_file: docker,
        pubspec_yaml: yaml
      },
      target
    }

    const res = await axios.post(
      `${base}/projects/${selectedProject.id}/deployments`,
      body,
      {
        headers: {
          Authorization: `Bearer ${idToken}`,
          'Content-Type': 'application/json'
        },
        validateStatus: (s) => (s >= 200 && s < 300) || s === 409
      }
    )

    if (res.status === 409) {
      throw new Error(
        res.data?.message ||
        'Duplicate deployment request.'
      )
    }
    //
    deploymentId.value = res.data.deploymentId

    // persist
    props.functionData.latest_deployment_id = res.data.deploymentId

    pollDeployment(selectedProject.id, res.data.deploymentId, idToken)

  } catch (err) {
    console.error('Deploy error:', err.response?.data || err.message)

    if (err.response?.status === 401) {
      error.value = "Session expired. Please login again."
      return
    }

    error.value =
      err.response?.data?.error?.message ||
      err.message ||
      'Deployment failed'
  } finally {
    deploying.value = false
  }
}

const getGcpConfig = async () => {
  const base = useDeploymentApiV1BaseUrl()
  const idToken = getIdToken()
  const selectedProject = getSelectedProject()

  const res = await axios.get(
    `${base}/projects/${selectedProject.id}/integrations/gcp/bucket/config`,
    {
      headers: { Authorization: `Bearer ${idToken}` }
    }
  )

  return res.data
}

const getAwsConfig = async () => {
  const base = useDeploymentApiV1BaseUrl()
  const idToken = getIdToken()
  const selectedProject = getSelectedProject()

  const res = await axios.get(
    `${base}/projects/${selectedProject.id}/integrations/aws/config`,
    {
      headers: { Authorization: `Bearer ${idToken}` }
    }
  )

  return res.data
}

const selectProvider = () => {
  showProviderModal.value = false
  deployFunction()
}

const getConnectedProvider = async (projectId, idToken) => {
  try {
    const base = useDeploymentApiV1BaseUrl()

    const res = await axios.get(
      `${base}/projects/${projectId}/integrations`,
      {
        headers: {
          Authorization: `Bearer ${idToken}`
        }
      }
    )

    const integrations = res.data?.integrations || []

    // find first connected provider
    const connected = integrations.find(
      (i) => i.status === 'connected'
    )

    if (!connected) {
      throw new Error('No connected cloud provider found')
    }

    return connected.provider.toLowerCase() // "azure" | "aws" | "gcp"
  } catch (err) {
    console.error('Failed to get provider:', err)
    throw err
  }
}

const pollDeployment = (projectId, id, idToken) => {
  if (pollTimer) {
    clearTimeout(pollTimer)
    pollTimer = null
  }

  const base = useDeploymentApiV1BaseUrl()
  const headers = { Authorization: `Bearer ${idToken}` }
  const startedAt = Date.now()
  let lastProgressAt = startedAt
  let lastProgressKey = ''

  const tick = async () => {
    try {
      const [statusRes, eventsRes] = await Promise.all([
        axios.get(`${base}/projects/${projectId}/deployments/${id}`, {
          headers
        }),
        axios.get(
          `${base}/projects/${projectId}/deployments/${id}/events?limit=100`,
          { headers }
        ).catch((err) => {
          console.warn('Deployment events polling skipped:', err)
          return { data: { events: [] } }
        })
      ])

      const dep = statusRes.data?.deployment
      const status = dep?.status ?? ''
      deploymentStatus.value = status
      deploymentEvents.value = eventsRes.data?.events ?? []

      const latestEvent = getLatestDeploymentEvent(deploymentEvents.value)
      const progressKey = createDeploymentProgressKey({
        status,
        events: deploymentEvents.value
      })
      const now = Date.now()
      const elapsedMs = now - startedAt

      if (progressKey !== lastProgressKey) {
        lastProgressKey = progressKey
        lastProgressAt = now
      }

      if (
        isDeploymentTerminalStatus(status) ||
        isDeploymentTerminalEventType(getDeploymentEventType(latestEvent))
      ) {
        deploymentStatusMessage.value = ''
        const failureMessage = getDeploymentFailureMessage({
          deployment: dep,
          events: deploymentEvents.value
        })
        if (failureMessage) {
          error.value = failureMessage
        }
        if (pollTimer) {
          clearTimeout(pollTimer)
          pollTimer = null
        }
        return
      }

      const timedOut = hasDeploymentMonitoringTimedOut({ elapsedMs })
      deploymentStatusMessage.value = getDeploymentMonitoringMessage({
        elapsedMs,
        idleMs: now - lastProgressAt,
        timedOut
      })

      if (timedOut) {
        deploymentStatus.value = 'monitoring_timed_out'
        pollTimer = null
        return
      }

      pollTimer = setTimeout(
        tick,
        getDeploymentPollingDelayMs({ elapsedMs })
      )
    } catch (err) {
      console.error('Polling error:', err)
      if (pollTimer) {
        clearTimeout(pollTimer)
        pollTimer = null
      }
      error.value =
        err.response?.data?.error?.message ||
        err.message ||
        'Failed to load deployment status'
    }
  }

  tick()
}

onBeforeUnmount(() => {
  if (pollTimer) {
    clearTimeout(pollTimer)
    pollTimer = null
  }
})

onMounted(() => {
  syncResolvedArtifacts()
})

watch(
  () => props.functionData,
  () => {
    syncResolvedArtifacts()
  },
  { deep: true }
)
</script>

<template>
  <div class="p-8">

    <!-- Header -->
    <h1 class="text-2xl font-semibold text-gray-800">
      Function Details
    </h1>
    <p class="text-gray-500 mt-1 mb-6">
      Manage and review your deployed and draft functions.
    </p>

    <!-- Main Grid -->
    <div class="grid grid-cols-2 gap-8">

      <!-- LEFT CARD -->
      <div class="bg-white rounded-xl shadow-sm border p-6 space-y-5">

        <!-- Deployed Function -->
        <div>
          <label class="text-sm font-medium text-gray-600">
            Deployed Function
          </label>
          <input type="text" :value="functionData?.artifact_uri || '—'"
            class="w-full mt-1 px-4 py-2 border rounded-md bg-gray-50 text-gray-500" disabled />
        </div>

        <!-- Function Name -->
        <div>
          <label class="text-sm font-medium text-gray-600">
            Function Name
          </label>
          <input type="text" :value="functionData?.name" class="w-full mt-1 px-4 py-2 border rounded-md bg-gray-50"
            disabled />
        </div>

        <!-- Description -->
        <div>
          <label class="text-sm font-medium text-gray-600">
            Description
          </label>
          <textarea :value="functionData?.description" rows="4"
            class="w-full mt-1 px-4 py-2 border rounded-md bg-gray-50 resize-none" disabled />
        </div>

        <!-- Access -->
        <div>
          <label class="text-sm font-medium text-gray-600">
            Access
          </label>
          <input type="text" :value="functionData?.access_management"
            class="w-full mt-1 px-4 py-2 border rounded-md bg-gray-50" disabled />
        </div>

        <!-- Buttons -->
        <div class="flex gap-4 pt-4">
          <button @click="$emit('back')"
            class="px-5 py-2 border border-[#42489E] text-[#42489E] rounded-md hover:bg-[#f3f4ff] transition">
            Back to Functions
          </button>

          <button @click="handleDeployClick" :disabled="deploying"
            class="px-5 py-2 bg-[#42489E] text-white rounded-md hover:opacity-90 transition disabled:opacity-50">
            {{ deploying ? 'Deploying...' : 'Deploy Function' }}
          </button>
        </div>

        <div v-if="deploymentId" class="text-green-600 text-sm mt-2">
          Deployment started (ID: {{ deploymentId }})
        </div>

        <div v-if="error" class="text-red-500 text-sm mt-2 whitespace-pre-wrap break-words">
          {{ error }}
        </div>

        <div v-if="deploymentStatus" class="mt-3 text-sm">
          Status:
          <span class="font-semibold text-blue-600">
            {{ deploymentStatus }}
          </span>
        </div>
        <div v-if="deploymentStatusMessage" class="mt-2 text-sm text-amber-700">
          {{ deploymentStatusMessage }}
        </div>

        <div v-if="deploymentEvents.length" class="mt-4">
          <h3 class="text-sm font-semibold text-gray-600 mb-2">
            Deployment Logs
          </h3>

          <div class="bg-black text-green-400 text-xs p-3 rounded h-40 overflow-auto">
            <div v-for="(event, i) in deploymentEvents" :key="event.id || i">
              {{ event.message }}
            </div>
          </div>
        </div>

      </div>

      <!-- RIGHT PANEL (CODE) -->
      <div class="bg-[#f8f9fb] rounded-xl border p-4 flex flex-col">

        <!-- Header -->
        <div class="flex justify-between items-center mb-3">
          <span class="text-sm font-medium text-gray-600">
            Function
          </span>
        </div>

        <!-- Code Block -->
        <div class="bg-[#eef1f6] rounded-lg p-4 overflow-auto h-[420px]">
          <pre class="text-sm text-gray-700 whitespace-pre-wrap">
{{ resolvedArtifacts.code || '// No code available' }}
          </pre>
        </div>

      </div>

    </div>

  </div>
  <div v-if="showProviderModal" class="fixed inset-0 bg-black bg-opacity-40 flex items-center justify-center z-50">

    <div class="bg-white rounded-lg p-6 w-full max-w-md shadow-lg">
      <h2 class="text-lg font-semibold mb-4">Select Provider</h2>

      <div class="space-y-3">
        <button v-for="provider in providerOptions" :key="provider"
          @click="selectedProvider = provider; selectProvider()"
          class="w-full px-4 py-2 bg-gray-100 hover:bg-[#42489E] hover:text-white rounded-lg text-left capitalize">
          {{ providerLabel(provider) }}
        </button>
      </div>

      <div class="flex justify-end mt-4">
        <button @click="showProviderModal = false" class="px-4 py-2 bg-gray-200 rounded-md">
          Cancel
        </button>
      </div>
    </div>
  </div>
</template>
