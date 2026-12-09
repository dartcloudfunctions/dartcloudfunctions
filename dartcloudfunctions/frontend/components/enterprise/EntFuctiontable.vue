<script setup>
import { ref, onMounted, onUnmounted, watch, nextTick } from 'vue'
import axios from 'axios'
import {
    useApiV1BaseUrl,
    useDeploymentApiV1BaseUrl
} from '~/composables/useApiBaseUrl'
import { useTenant } from '~/composables/useTenant'
import { getTenantRequestHeaders } from '~/composables/useTenantOrganization'
import { resetFunctionBuilder, useFunctionBuilder } from '~/composables/useFunctionBuilder'
import {
    hydrateFunctionArtifactsFromDeployment,
    resolveFunctionArtifactFiles,
    validateFunctionArtifactFiles
} from '~/utils/functionDeployment'
import {
    createDeploymentProgressKey,
    getDeploymentEventType,
    getDeploymentMonitoringMessage,
    getDeploymentPollingDelayMs,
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

// Components
import SettingsPlan from '../shared/SettingsPlan.vue'
import ProjectDropdown from '../shared/ProjectDropdown.vue'
import EntFuncs from '../components/enterprise/function-steps/FuncStepOne.vue'
import FunctionDetails from '../components/enterprise/FunctionDetails.vue'

// --- State ---
const functionsList = ref([])
const loading = ref(false)
const errorMessage = ref('')
const idToken = localStorage.getItem('idToken')
const organizationName = ref(
    localStorage.getItem('current_organization') ||
    localStorage.getItem('organization_name') ||
    ''
)

const undeployPollRef = ref(null)
const builder = useFunctionBuilder()

const selectedFunction = ref(null)

// UI control
const activeView = ref('list') // "list" | "create" | "plan"
const showDropdown = ref(null)
const menuOptions = ref([
    { label: 'View Details', action: 'view' },
    { label: 'Edit Function', action: 'edit' },
    { label: 'Redeploy function', action: 'redeploy' },
    { label: 'Undeploy function', action: 'undeploy' },
    { label: 'Delete Function', action: 'delete' },
])

const showDeleteModal = ref(false)
const functionToDelete = ref(null)
const deleting = ref(false)
const deleteError = ref('')

const undeploying = ref(false)
const undeployError = ref('')
const showUndeployModal = ref(false)
const functionToUndeploy = ref(null)

// Provider connection state for redeploy flow
const providerOptions = ref([])
const selectedProvider = ref('')
const showProviderModal = ref(false)
const pendingRedeployFunction = ref(null)

// Selected project
const selectedProject = ref(null)
const organization = ref(localStorage.getItem('organization_name') || '')
const { fetchTenant } = useTenant()
const authHeaders = () => getTenantRequestHeaders(localStorage.getItem('idToken') || idToken || '')

const hydrateArtifactsForFunction = async (func) => {
    if (!func?.id || !selectedProject.value?.id || !func?.latest_deployment_id || !idToken) {
        return resolveFunctionArtifactFiles(func, { preferStored: true })
    }

    const resolved = resolveFunctionArtifactFiles(func, { preferStored: true })
    if (resolved.code && resolved.docker && resolved.yaml) {
        return resolved
    }

    try {
        await hydrateFunctionArtifactsFromDeployment({
            apiBaseUrl: useDeploymentApiV1BaseUrl(),
            projectId: selectedProject.value.id,
            deploymentId: func.latest_deployment_id,
            functionId: func.id,
            idToken,
        })
    } catch (err) {
        console.warn('Failed to hydrate function artifacts from deployment metadata:', err)
    }

    return resolveFunctionArtifactFiles(func, { preferStored: true })
}

// Fetch connected providers for the selected project
const fetchConnectedProviders = async () => {
    const base = useDeploymentApiV1BaseUrl()

    const res = await axios.get(
        `${base}/projects/${selectedProject.value.id}/integrations`,
        {
            headers: authHeaders()
        }
    )

    return filterAllowedProviders(
        (res.data?.integrations || [])
            .filter(i => i.status === 'connected')
            .map(i => i.provider)
    )
}

const handleRedeployClick = async (func) => {
    try {
        errorMessage.value = ''

        const providers = await fetchConnectedProviders()

        if (!providers.length) {
            errorMessage.value = "No connected provider found"
            return
        }

        // ✅ If only one → auto use
        if (providers.length === 1) {
            selectedProvider.value = providers[0]
            redeployFunction(func)
            return
        }

        // ✅ Multiple → show modal
        providerOptions.value = providers
        pendingRedeployFunction.value = func
        showProviderModal.value = true

    } catch (err) {
        errorMessage.value = err.message || "Failed to fetch providers"
    }
}

const fetchDeploymentStatus = async (deploymentId) => {
    if (!deploymentId || !selectedProject.value?.id) return null

    try {
        const res = await axios.get(
            `${useDeploymentApiV1BaseUrl()}/projects/${selectedProject.value.id}/deployments/${deploymentId}`,
            {
                headers: authHeaders()
            }
        )

        console.log("📡 Deployment API response:", res.data)

        return res.data?.deployment || null

    } catch (err) {
        console.error("❌ Failed to fetch deployment status:", err)
        return null
    }
}

// --- Fetch Functions ---
const fetchFunctions = async () => {
    if (!selectedProject.value?.id) return
    loading.value = true
    errorMessage.value = ''
    try {
        const response = await axios.get(
            `${useApiV1BaseUrl()}/functions/${selectedProject.value.id}`,
            {
                headers: authHeaders(),
            }
        )
        functionsList.value = response.data?.data || []
    } catch (err) {
        console.error("Fetch functions error:", err.response?.status, err.response?.data || err.message)
        errorMessage.value = 'Failed to load functions.'
    } finally {
        loading.value = false
    }

    if (functionsList.value.length) {
        const func = functionsList.value[0]

        const deployment = await fetchDeploymentStatus(func.latest_deployment_id)

        console.log("🔥 Deployment full object:", deployment)
    }
}

const deleteFunction = async () => {
    if (!functionToDelete.value?.id) return

    deleting.value = true
    deleteError.value = ''

    try {
        await axios.delete(
            `${useApiV1BaseUrl()}/functions/${functionToDelete.value.id}`,
            {
                headers: authHeaders(),
            }
        )

        // ✅ success
        showDeleteModal.value = false
        functionToDelete.value = null
        await fetchFunctions()

    } catch (err) {
        const code = err.response?.data?.error?.code

        if (code === 'FUNCTION_DELETE_CONFLICT') {
            deleteError.value = 'Function is still deployed. Please undeploy first.'
            return
        }

        deleteError.value =
            err.response?.data?.error?.message ||
            'Failed to delete function'
    } finally {
        deleting.value = false
    }
}


const undeployFunction = async () => {
    if (!functionToUndeploy.value?.id || !selectedProject.value?.id) return

    undeploying.value = true
    undeployError.value = ''

    try {
        const deploymentId = functionToUndeploy.value.latest_deployment_id

        if (!deploymentId) {
            undeployError.value = 'Function is not deployed.'
            return
        }

        const res = await axios.post(
            `${useDeploymentApiV1BaseUrl()}/projects/${selectedProject.value.id}/deployments/${deploymentId}/undeploy`,
            {},
            {
                headers: authHeaders(),
            }
        )

        const newDeploymentId = res.data?.deploymentId

        // start polling
        if (newDeploymentId) {
            pollUndeployStatus(newDeploymentId)
        }

        showUndeployModal.value = false
        functionToUndeploy.value = null

    } catch (err) {
        const errorCode = err.response?.data?.code
        const errorMessage = err.response?.data?.error
        const backendMessage = err.response?.data?.message

        if (errorCode === 'UNDEPLOY_ALREADY_IN_PROGRESS') {
            undeployError.value = 'Undeploy already in progress. Please wait...'
            return
        }

        if (errorMessage === 'Undeploy already in progress') {
            undeployError.value = 'Undeploy already in progress. Please wait...'
            return
        }

        // fallback to backend message if exists
        undeployError.value =
            backendMessage ||
            errorMessage ||
            'Failed to undeploy function'
    } finally {
        undeploying.value = false
    }
}

const pollUndeployStatus = (deploymentId) => {
    const base = useDeploymentApiV1BaseUrl()

    if (undeployPollRef.value) {
        clearInterval(undeployPollRef.value)
        undeployPollRef.value = null
    }

    undeployPollRef.value = setInterval(async () => {
        try {
            const res = await axios.get(
                `${base}/projects/${selectedProject.value.id}/deployments/${deploymentId}/events`,
                {
                    headers: authHeaders(),
                }
            )

            const events = res.data?.events || []
            if (!events.length) return

            const latestEventObj = [...events]
                .sort((a, b) => new Date(b.createdAt) - new Date(a.createdAt))[0]

            const latestEvent = latestEventObj?.eventType

            if (
                latestEvent === 'undeploy.succeeded' ||
                latestEvent === 'deployment.undeployed'
            ) {
                clearInterval(undeployPollRef.value)
                undeployPollRef.value = null

                await fetchFunctions()
            }

            if (latestEvent === 'undeploy.failed') {
                clearInterval(undeployPollRef.value)
                undeployPollRef.value = null

                undeployError.value = "Undeploy failed"
            }

        } catch (err) {
            clearInterval(undeployPollRef.value)
            undeployPollRef.value = null
            console.error("Polling error:", err)
        }
    }, 3000)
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

const selectAction = async (action, func) => {
    showDropdown.value = null
    await nextTick()

    if (isActionDisabled(action, func)) {
        if (action === 'redeploy') {
            errorMessage.value = 'Redeploy needs saved code, Dockerfile, and pubspec.yaml for this function.'
        } else if (action === 'undeploy') {
            errorMessage.value = 'Only deployed functions can be undeployed.'
        }
        return
    }

    if (action === 'view') {
        await hydrateArtifactsForFunction(func)
        selectedFunction.value = func
        activeView.value = 'details'
    }

    if (action === 'edit') {
        selectedFunction.value = func

        activeView.value = 'create'

        localStorage.setItem("edit_mode", "true")
        localStorage.setItem("edit_function", JSON.stringify(func))

        localStorage.setItem("funcName", func.name || "")
        localStorage.setItem("funcDescription", func.description || "")
        localStorage.setItem("access", func.access_management || "private")

        const { code, docker, yaml } = await hydrateArtifactsForFunction(func)
        builder.code = code
        builder.docker = docker
        builder.yaml = yaml
        localStorage.setItem("uploadedFunctionContent", code)
        localStorage.setItem("uploadedDockerContent", docker)
        localStorage.setItem("uploadedYamlContent", yaml)
    }

    if (action === 'redeploy') {
        await handleRedeployClick(func)
    }

    if (action === 'undeploy') {
        functionToUndeploy.value = func
        showUndeployModal.value = true
    }

    if (action === 'delete') {
        functionToDelete.value = func
        showDeleteModal.value = true
    }
}

const selectProvider = () => {
    showProviderModal.value = false

    if (pendingRedeployFunction.value) {
        redeployFunction(pendingRedeployFunction.value)
        pendingRedeployFunction.value = null
    }
}

// --- View Switch Functions ---
const openCreateFunction = () => {
    resetCreateFlow()

    activeView.value = 'create'
}

const openPlanView = () => {
    activeView.value = 'plan'
}

const backToList = () => {
    activeView.value = 'list'
    fetchFunctions()
}

const resetCreateFlow = () => {
    resetFunctionBuilder()

    const createFlowKeys = [
        'edit_mode',
        'edit_function',
        'function_created',
        'funcName',
        'funcDescription',
        'triggerType',
        'uploadedFunctionContent',
        'uploadedFunctionName',
        'uploadedDockerContent',
        'uploadedDockerName',
        'uploadedYamlContent',
        'uploadedYamlName',
        'runtimeVersion',
    ]

    createFlowKeys.forEach((key) => localStorage.removeItem(key))

    localStorage.setItem('triggerType', 'public')
}

// --- On Mounted ---
onMounted(() => {
    const savedProject = JSON.parse(localStorage.getItem('project_created') || null)
    if (savedProject) {
        selectedProject.value = savedProject
        fetchFunctions()
    }

    loadProject()

    fetchTenant({ force: true }).then(currentTenant => {
        if (currentTenant?.name) {
            organizationName.value = currentTenant.name
            organization.value = currentTenant.name
        }
    })
})
onUnmounted(() => {
    if (undeployPollRef.value) {
        clearInterval(undeployPollRef.value)
        undeployPollRef.value = null
    }
    if (deploymentPollRef.value) {
        clearTimeout(deploymentPollRef.value)
        deploymentPollRef.value = null
    }
})

// --- Handle project selection ---
const onProjectSelected = (proj) => {
    selectedProject.value = proj
    localStorage.setItem('project_created', JSON.stringify(proj))
}

const redeployFunction = async (func) => {
    if (!func?.id || !selectedProject.value?.id) return

    try {
        const base = useDeploymentApiV1BaseUrl()
        const idToken = localStorage.getItem("idToken")

        const provider = selectedProvider.value
        if (!provider) throw new Error("No connected provider")

        let target

        if (provider === 'gcp') {
            const config = await fetchGcpConfig()

            if (!config?.runtimeTarget) {
                throw new Error('GCP runtimeTarget missing in integration config')
            }

            target = {
                region: config.region,
                artifactRepository: config.artifactRepository,
                namespace: config.namespace || 'default',
                deploymentName: `dcf-${func.id}`,
                containerName: config.bucketName,
                runtimeTarget: config.runtimeTarget
            }
        } else if (provider === 'aws') {
            const config = await fetchAwsConfig()

            if (!isCompleteAwsDeploymentConfig(config)) {
                throw new Error('AWS deployment configuration is incomplete')
            }

            target = buildAwsDeploymentTarget(config)
        } else if (provider === 'azure') {
            target = {}
        } else {
            throw new Error(`Unsupported provider: ${provider}`)
        }

        // ✅ 2. artifacts
        const { code, docker, yaml } = await hydrateArtifactsForFunction(func)

        const artifactError = validateFunctionArtifactFiles({ code, docker, yaml })
        if (artifactError) {
            errorMessage.value = artifactError
            return
        }

        const clientRequestId = `redeploy-${Date.now()}-${func.id}`

        // ✅ 4. call API
        const res = await axios.post(
            `${base}/projects/${selectedProject.value.id}/deployments`,
            {
                projectId: selectedProject.value.id,
                functionId: func.id,
                provider,
                clientRequestId,
                target, // ⭐ REQUIRED
                artifactFiles: {
                    code_file: code,
                    docker_file: docker,
                    pubspec_yaml: yaml
                }
            },
            {
                headers: authHeaders()
            }
        )

        const deploymentId = res.data?.deploymentId
        if (!deploymentId) throw new Error("No deploymentId")

        deploymentStatusMap.value[deploymentId] = 'queued'
        func.latest_deployment_id = deploymentId

        pollDeploymentStatus(deploymentId)

    } catch (err) {
        console.error("Redeploy error:", err.response?.data || err.message)

        errorMessage.value =
            err.response?.data?.error?.message ||
            err.message ||
            "Redeploy failed"
    }
}

const deploymentPollRef = ref(null)

const pollDeploymentStatus = (deploymentId) => {
    const base = useDeploymentApiV1BaseUrl()

    if (deploymentPollRef.value) {
        clearTimeout(deploymentPollRef.value)
        deploymentPollRef.value = null
    }

    const startedAt = Date.now()
    let lastProgressAt = startedAt
    let lastProgressKey = ''

    const tick = async () => {
        try {
            const [statusRes, eventsRes] = await Promise.all([
                axios.get(
                    `${base}/projects/${selectedProject.value.id}/deployments/${deploymentId}`,
                    {
                        headers: authHeaders()
                    }
                ),
                axios.get(
                    `${base}/projects/${selectedProject.value.id}/deployments/${deploymentId}/events?limit=100`,
                    {
                        headers: authHeaders()
                    }
                ).catch((err) => {
                    console.warn('Deployment events polling skipped:', err)
                    return { data: { events: [] } }
                })
            ])

            const status = statusRes.data?.deployment?.status ?? ''
            const events = eventsRes.data?.events || []
            const latestEvent = getLatestDeploymentEvent(events)
            deploymentStatusMap.value[deploymentId] = status

            const now = Date.now()
            const elapsedMs = now - startedAt
            const progressKey = createDeploymentProgressKey({ status, events })

            if (progressKey !== lastProgressKey) {
                lastProgressKey = progressKey
                lastProgressAt = now
            }

            if (
                isDeploymentTerminalStatus(status) ||
                isDeploymentTerminalEventType(getDeploymentEventType(latestEvent))
            ) {

                errorMessage.value = ''
                clearTimeout(deploymentPollRef.value)
                deploymentPollRef.value = null

                await fetchFunctions()
                return
            }

            const timedOut = hasDeploymentMonitoringTimedOut({ elapsedMs })
            const monitoringMessage = getDeploymentMonitoringMessage({
                elapsedMs,
                idleMs: now - lastProgressAt,
                timedOut
            })

            if (monitoringMessage) {
                errorMessage.value = monitoringMessage
            }

            if (timedOut) {
                deploymentStatusMap.value[deploymentId] = 'monitoring_timed_out'
                deploymentPollRef.value = null
                return
            }

            deploymentPollRef.value = setTimeout(
                tick,
                getDeploymentPollingDelayMs({ elapsedMs })
            )
        } catch (err) {
            clearTimeout(deploymentPollRef.value)
            deploymentPollRef.value = null
        }
    }

    tick()
}
const deploymentStatusMap = ref({})

const getDisplayStatus = (func) => {
    const liveStatus =
        deploymentStatusMap.value[func.latest_deployment_id] ||
        deploymentStatusMap.value[func.id]

    if (liveStatus) return liveStatus

    if (func.latest_deployment_status) {
        if (
            func.latest_deployment_status === 'succeeded' &&
            func.status === 'undeployed'
        ) {
            return 'undeployed'
        }

        return func.latest_deployment_status
    }

    return func.status || "unknown"
}

const getStatusClass = (func) => {
    const status = getDisplayStatus(func)

    if (status === 'succeeded') return 'bg-green-600'
    if (status === 'failed' || status === 'monitoring_timed_out') return 'bg-red-600'
    if (status === 'queued' || status === 'building') return 'bg-yellow-500'

    return 'bg-gray-500'
}

const isDeployingStatus = (status) =>
    ['queued', 'building', 'deploying', 'undeploying', 'pending'].includes(status)

const isActionDisabled = (action, func) => {
    const status = getDisplayStatus(func)

    if (action === 'redeploy') return isDeployingStatus(status)
    if (action === 'undeploy') return status !== 'succeeded'
    if (action === 'delete') return false

    return false
}

const formatDate = (value) => {
    if (!value) return '-'
    const date = new Date(value)
    return Number.isNaN(date.getTime()) ? '-' : date.toLocaleString()
}

const fetchGcpConfig = async () => {
    const res = await axios.get(
        `${useDeploymentApiV1BaseUrl()}/projects/${selectedProject.value.id}/integrations/gcp/bucket/config`,
        {
            headers: authHeaders()
        }
    )

    return res.data
}

const fetchAwsConfig = async () => {
    const res = await axios.get(
        `${useDeploymentApiV1BaseUrl()}/projects/${selectedProject.value.id}/integrations/aws/config`,
        {
            headers: authHeaders()
        }
    )

    return res.data
}
</script>

<template>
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
    <div class=" p-12 rounded-lg min-w-[320px] max-w-full mt-10">


        <!-- Create Function View -->
        <EntFuncs v-if="activeView === 'create'" @back="backToList" @goBackToFunctions="backToList" />

        <FunctionDetails v-else-if="activeView === 'details'" :key="selectedFunction?.id"
            :functionData="selectedFunction" @back="backToList" />

        <!-- Plan Upgrade View -->
        <SettingsPlan v-else-if="activeView === 'plan'" @back="backToList" />

        <!-- Function List View -->
        <div v-else>


            <!-- Project Dropdown -->


            <!-- Tabs + Create -->
            <div class="flex justify-between items-center mb-6 mt-4">

                <button data-tour="create-function-btn" @click="openCreateFunction"
                    class="px-12 py-2 bg-[#42489E] text-white rounded-lg gap-2">
                    Create Function
                </button>
                <div class="flex gap-4">
                    <ProjectDropdown @selected="onProjectSelected" :organization="organizationName" />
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
                <div v-if="!loading && !errorMessage && !functionsList.length" class="text-center py-10 text-gray-500">
                    No functions found for this project.
                </div>

                <div v-for="(func, index) in functionsList" :key="func.id"
                    class="grid grid-cols-[3fr_3fr_3fr_3fr_2.5fr_3fr] gap-6 p-4 border-b border-gray-200">
                    <div class="font-medium text-gray-700 truncate">{{ func.name }}</div>

                    <div class="flex items-center gap-3 min-w-0">
                        <div
                            class="w-8 h-8 sm:w-10 sm:h-10 rounded-full bg-gray-300 flex items-center justify-center flex-shrink-0">
                            <span class="text-white font-semibold text-sm sm:text-base">
                                {{ func.last_change_by ? func.last_change_by[0].toUpperCase() : 'U' }}
                            </span>
                        </div>
                        <div class="text-[#42489E] whitespace-nowrap overflow-hidden text-ellipsis">
                            {{ func.last_change_by }}
                        </div>
                    </div>

                    <div>{{ formatDate(func.created_at) }}</div>
                    <div class="truncate">{{ func.description || '-' }}</div>

                    <div class="flex items-center gap-2">
                        <span class="bg-green-800 text-white rounded-full px-3 py-1 text-sm"
                            :class="getStatusClass(func)">
                            {{ getDisplayStatus(func) }}
                        </span>
                    </div>

                    <div class="relative">
                        <button @click="toggleDropdown(index)" class="flex items-center">
                            <img src="/icons/dot-three.svg" alt="dots" class="w-6 h-6" />
                        </button>

                        <div v-if="showDropdown === index" @click.stop
                            class="absolute right-0 bg-white rounded-md mt-2 w-48 z-10 border border-gray-200">
                            <ul class="text-sm text-gray-700">
                                <li v-for="(option, i) in menuOptions" :key="i">
                                    <button @click.stop="selectAction(option.action, func)"
                                        :disabled="isActionDisabled(option.action, func)"
                                        class="w-full text-left px-4 py-2 disabled:text-gray-400 disabled:cursor-not-allowed">
                                        {{ option.label }}
                                    </button>
                                    <div v-if="i !== menuOptions.length - 1"
                                        class="mx-auto my-1 w-4/5 border-t border-gray-300"></div>
                                </li>
                            </ul>
                        </div>
                    </div>
                </div>
            </div>

            <!-- Upgrade Plan Section -->
            <div class="pt-24"></div>

        </div>

        <!-- DELETE CONFIRMATION MODAL -->
        <div v-if="showDeleteModal" class="fixed inset-0 bg-black bg-opacity-40 flex items-center justify-center z-50">
            <div class="bg-white rounded-lg p-6 w-full max-w-md shadow-lg">
                <h2 class="text-lg font-semibold mb-4">Delete Function</h2>

                <p class="text-gray-600 mb-6">
                    Are you sure you want to delete
                    <span class="font-semibold">{{ functionToDelete?.name }}</span>?
                    This action cannot be undone.
                </p>

                <p v-if="deleteError" class="text-red-600 text-sm mb-3">
                    {{ deleteError }}
                </p>
                <div class="flex justify-end gap-3">
                    <button @click="showDeleteModal = false" class="px-4 py-2 bg-gray-200 rounded-md">
                        Cancel
                    </button>

                    <button @click="deleteFunction" :disabled="deleting"
                        class="px-4 py-2 bg-red-600 text-white rounded-md disabled:opacity-50">
                        {{ deleting ? 'Deleting...' : 'Delete' }}
                    </button>
                </div>
            </div>
        </div>

        <!-- UNDEPLOY CONFIRMATION MODAL -->
        <div v-if="showUndeployModal"
            class="fixed inset-0 bg-black bg-opacity-40 flex items-center justify-center z-50">
            <div class="bg-white rounded-lg p-6 w-full max-w-md shadow-lg">
                <h2 class="text-lg font-semibold mb-4">Undeploy Function</h2>

                <p class="text-gray-600 mb-6">
                    Are you sure you want to undeploy
                    <span class="font-semibold">{{ functionToUndeploy?.name }}</span>?
                    This will remove its live endpoint.
                </p>

                <p v-if="undeployError" class="text-red-600 text-sm mb-3">
                    {{ undeployError }}
                </p>

                <div class="flex justify-end gap-3">
                    <button @click="showUndeployModal = false" class="px-4 py-2 bg-gray-200 rounded-md">
                        Cancel
                    </button>

                    <button @click="undeployFunction" :disabled="undeploying"
                        class="px-4 py-2 bg-yellow-500 text-white rounded-md disabled:opacity-50">
                        {{ undeploying ? 'Undeploying...' : 'Undeploy' }}
                    </button>
                </div>
            </div>
        </div>
    </div>
</template>
