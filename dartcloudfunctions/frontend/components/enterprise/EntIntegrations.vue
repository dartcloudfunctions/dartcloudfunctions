<script setup>
import { ref, reactive, watch, onMounted, onUnmounted, computed } from 'vue'
import axios from 'axios'
import azureIcon from '@/assets/icons/Azure.svg'
import awsIcon from '@/assets/icons/AWS.svg'
import gcpIcon from '@/assets/icons/GCP.svg'
import AwsOidcSetup from '~/components/shared/AwsOidcSetup.vue'
import { useApiBaseUrl } from '~/composables/useApiBaseUrl'
import { useBucketIntegration } from '~/composables/useBucketIntegration'
import { getTenantRequestHeaders } from '~/composables/useTenantOrganization'
import {
  buildGcpCustomerSetupState,
  DEFAULT_GCP_WORKLOAD_IDENTITY_POOL,
  DEFAULT_GCP_WORKLOAD_IDENTITY_PROVIDER,
  resolveGcpWifFixState
} from '~/utils/gcpWifFix'
import {
  isCompleteGcpDeploymentConfig,
  normalizeGcpDeploymentConfig
} from '~/utils/gcpDeploymentConfig'
import { isCompleteAwsDeploymentConfig } from '~/utils/awsDeploymentConfig'
import {
  canUseGkeRuntimeForCurrentPlan,
  isProviderAllowedForCurrentPlan,
  isProviderComingSoonForCurrentPlan
} from '~/utils/providerEntitlements'

const {
  bucketName,
  isChecking,
  isSaving: bucketSaving,
  error: bucketError,
  isValid,
  checkBucket,
  saveBucket
} = useBucketIntegration()

const createStorageConfigState = () => ({
  configured: false,
  bucketName: '',
  storageAccountName: '',
  region: '',
  artifactRepository: '',
  runtimeTarget: 'cloud_run',
  serviceName: '',
  namespace: 'default',
  codebuildProject: '',
  roleArn: '',
  ecrRepositoryUri: '',
  lambdaExecutionRoleArn: '',
  checking: false
})

const storageConfig = reactive({
  Azure: createStorageConfigState(),
  AWS: createStorageConfigState(),
  GCP: createStorageConfigState()
})

const azureIntegrationConfig = ref(null)
const azurePendingVerification = ref(false)

const gcpBucketName = ref('')
const gcpDeploymentRegion = ref('')
const gcpArtifactRepository = ref('')
const gcpRuntimeTarget = ref('cloud_run')
const gcpServiceName = ref('')
const gcpNamespace = ref('default')
const awsCodebuildProject = ref('')
const awsEcrRepositoryUri = ref('')
const awsLambdaExecutionRoleArn = ref('')
const isAwsStorageRuntimeInputMissing = computed(
  () =>
    !awsCodebuildProject.value.trim() ||
    !awsEcrRepositoryUri.value.trim() ||
    !awsLambdaExecutionRoleArn.value.trim()
)
const gcpBucketConfigured = ref(false)
const gcpBucketLoading = ref(false)
const gcpBucketError = ref('')
const showCommands = ref(false)
const allowGkeRuntimeTarget = computed(() => canUseGkeRuntimeForCurrentPlan())

const normalizeCurrentGcpRuntimeTarget = (runtimeTarget) => {
  const normalized = runtimeTarget?.toString().trim().toLowerCase().replaceAll('-', '_') || ''
  if (normalized === 'cloudrun') return 'cloud_run'
  if (normalized === 'cloud_run') return 'cloud_run'
  if (normalized === 'gke') return allowGkeRuntimeTarget.value ? 'gke' : ''
  return ''
}


const providerIcons = {
  Azure: azureIcon,
  AWS: awsIcon,
  GCP: gcpIcon
}

const supportsStorageConfig = (provider) => {
  return provider === 'Azure' || provider === 'AWS' || provider === 'GCP'
}

const getStorageConfigState = (provider) => {
  return supportsStorageConfig(provider) ? storageConfig[provider] : null
}

const resetStorageConfigState = (provider) => {
  const state = getStorageConfigState(provider)
  if (!state) return

  Object.assign(state, createStorageConfigState())
}

const resetAllStorageConfigStates = () => {
  Object.keys(storageConfig).forEach((provider) => {
    resetStorageConfigState(provider)
  })
}

const isStorageConfigured = (provider) => {
  const state = getStorageConfigState(provider)
  if (!state?.configured) return false

  if (provider === 'GCP') {
    return isCompleteGcpDeploymentConfig(state, {
      allowGke: allowGkeRuntimeTarget.value
    })
  }
  if (provider === 'AWS') {
    return isCompleteAwsDeploymentConfig(state)
  }

  return true
}

const isCheckingStorageConfig = (provider) => {
  return Boolean(getStorageConfigState(provider)?.checking)
}

const getConfiguredBucketName = (provider) => {
  return getStorageConfigState(provider)?.bucketName || ''
}

const getConfiguredStorageAccount = (provider) => {
  return getStorageConfigState(provider)?.storageAccountName || ''
}

/* -----------------------------------
   Azure Integration Progress
----------------------------------- */

const azureProgress = computed(() => {
  if (!cloudStatus.Azure.connected) return 0
  if (cloudStatus.Azure.connected && !azureResourcesDeployed.value) return 50
  if (cloudStatus.Azure.connected && azureResourcesDeployed.value) return 100
  return 0
})

/* -----------------------------------
   Step Tracker
----------------------------------- */
const stepIndex = ref(0)
const props = defineProps({
  organization: {
    type: String,
    default: ''
  }
})
const storedOrganization = ref('')

/* -----------------------------------
   Project Selection
----------------------------------- */
const currentProject = ref(null)
const projectId = ref('')
const projects = ref([])
const projectsLoading = ref(false)
const projectsError = ref('')
const projectContinueLoading = ref(false)
const getProjectValue = (project) => {
  return (
    project?.id ||
    project?.uid ||
    project?.project_id ||
    project?.projectId ||
    project?.uuid ||
    project?.slug ||
    ''
  )
}

const getProjectLabel = (project) => {
  return (
    project?.project_name ||
    project?.projectName ||
    project?.name ||
    project?.display_name ||
    project?.displayName ||
    project?.project ||
    project?.title ||
    'Untitled Project'
  )
}

const extractProjectsFromResponse = (payload) => {
  if (Array.isArray(payload)) return payload
  if (Array.isArray(payload?.data)) return payload.data
  if (Array.isArray(payload?.projects)) return payload.projects
  if (Array.isArray(payload?.data?.projects)) return payload.data.projects
  if (Array.isArray(payload?.data?.items)) return payload.data.items
  if (Array.isArray(payload?.items)) return payload.items
  return []
}

const normalizedProjects = computed(() => {
  return projects.value
    .map((project) => ({
      raw: project,
      value: getProjectValue(project),
      label: getProjectLabel(project)
    }))
    .filter((project) => project.value)
})

const selectedProject = computed(() => {
  if (!currentProject.value) return null

  return (
    normalizedProjects.value.find((project) => {
      return project.value === currentProject.value
    })?.raw || null
  )
})

/* -----------------------------------
   Cloud States
----------------------------------- */
const cloudStatus = reactive({
  GCP: { connected: false, details: null },
  AWS: { connected: false, details: null },
  Azure: { connected: false, details: null }
})

const isPlanProviderAllowed = (provider) => {
  return isProviderAllowedForCurrentPlan(provider)
}

const isPlanProviderComingSoon = (provider) => {
  return isProviderComingSoonForCurrentPlan(provider)
}

const visibleCloudStatus = computed(() => {
  return Object.fromEntries(
    Object.entries(cloudStatus).filter(([provider]) => (
      isPlanProviderAllowed(provider) || isPlanProviderComingSoon(provider)
    ))
  )
})

const showDisconnectModal = ref(false)
const providerToDisconnect = ref('')
const disconnectLoading = ref(false)

/* -----------------------------------
   Provider & Modal State
----------------------------------- */
const activeProvider = ref('')
const showModal = ref(false)
const integrationMethod = ref('')

/* -----------------------------------
   GCP Manual Configuration
----------------------------------- */
const gcpProjectId = ref('')
const gcpServiceAccount = ref('')
const gcpLoading = ref(false)
const gcpError = ref('')
const gcpVerifyError = ref(null)
const gcpPendingVerification = ref(false)

/* -----------------------------------
   Azure WIF Configuration
----------------------------------- */
const azureForm = reactive({
  tenantId: '',
  clientId: '',
  subscriptionId: '',
  resourceGroupName: 'dartcloudfunctions'
})

const isAzureFormValid = computed(() => {
  return (
    azureForm.tenantId?.trim() &&
    azureForm.clientId?.trim() &&
    azureForm.subscriptionId?.trim() &&
    azureForm.resourceGroupName?.trim()
  )
})

const goToAzureResourcesStep = () => {
  if (!isPlanProviderAllowed('Azure')) return
  activeProvider.value = 'Azure'
  stepIndex.value = 4
}

const showAzureIntroModal = ref(false)
const handleAzureConnectClick = () => {
  if (!isPlanProviderAllowed('Azure')) return

  if (cloudStatus.Azure.connected) {
    handleCloudConnect('Azure')
    return
  }

  const seen = localStorage.getItem('azureConnectIntroSeen')

  if (!seen) {
    showAzureIntroModal.value = true
  } else {
    handleCloudConnect('Azure')
  }
}

const azureCorrelationId = ref('')
const azureClientId = ref('')

const azureLoading = ref(false)
const azureError = ref('')
const azureSetupOpened = ref(false)

const showManualAzureModal = ref(false)
const azureIssuer = ref('')
const azureServiceAccountSubject = ref('')

/* -----------------------------------
   Azure Resource Deployment
----------------------------------- */

const azureResourcesLoading = ref(false)
const azureResourcesError = ref('')
const azureResourcesDeployed = ref(false)
const azureDeploymentRegion = ref('')

const azureRegions = [
  'eastus',
  'eastus2',
  'westus',
  'westus2',
  'centralus',
  'northcentralus',
  'southcentralus',
  'westeurope',
  'northeurope',
  'uksouth',
  'ukwest',
  'southeastasia',
  'eastasia',
  'australiaeast'
]

const copyToClipboard = async (value) => {
  try {
    await navigator.clipboard.writeText(value)
    notify('Copied to clipboard')
  } catch (err) {
    notify('Failed to copy')
  }
}
/* -----------------------------------
   Toast Notifications
----------------------------------- */
const toastVisible = ref(false)
const toastText = ref('')

/* -----------------------------------
   Emits
----------------------------------- */
const emit = defineEmits(['connected'])

/* -----------------------------------
   Constants
----------------------------------- */
const API_URL = useApiBaseUrl()

const getAzurePendingStorageKey = (projectKey = projectId.value) =>
  `azurePendingSetup:${projectKey || 'unknown'}`


/* -----------------------------------
   Helpers
----------------------------------- */
const notify = (msg) => {
  toastText.value = msg
  toastVisible.value = true
  setTimeout(() => (toastVisible.value = false), 3000)
}

const getAuthToken = () => {
  if (!import.meta.client) return ''

  return localStorage
    .getItem('idToken')
    ?.trim()
    .replace(/^Bearer\s+/i, '') || ''
}

const getAuthHeader = () => {
  const token = getAuthToken()
  if (!token) return null
  return `Bearer ${token}`
}

const getTenantHeaders = () => {
  const token = getAuthToken()
  return token ? getTenantRequestHeaders(token) : null
}

const formatDetailLabel = (key) => {
  const labels = {
    serviceAccount: 'Service Account',
    privateURL: 'Private URL',
    projectId: 'Project ID',
    accountId: 'Account ID',
    roleArn: 'Role ARN',
    region: 'Region',
    bucketName: 'Bucket',
    codebuildProject: 'CodeBuild Project',
    tenantId: 'Tenant ID',
    clientId: 'Application (Client) ID',
    subscriptionId: 'Subscription ID',
    resourceGroup: 'Resource Group',
    servicePrincipalObjectId: 'Service Principal Object ID'
  }
  return labels[key] || key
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
      accountId: config.aws_account_id || integration?.account_identifier || null,
      roleArn: config.role_arn || null,
      region: config.region || null,
      bucketName: config.bucket_name || null,
      codebuildProject: config.codebuild_project || null
    })
  }

  if (providerKey === 'Azure') {
    return filterDetails({
      tenantId: config.tenant_id || null,
      clientId: config.client_id || null,
      subscriptionId: config.subscription_id || integration?.account_identifier || null,
      resourceGroup: config.resource_group || null,
      servicePrincipalObjectId: config.service_principal_object_id || null
    })
  }

  return null
}

const resetGcpForm = () => {
  gcpProjectId.value = ''
  gcpServiceAccount.value = ''
  gcpProjectNumber.value = ''
  gcpPool.value = DEFAULT_GCP_WORKLOAD_IDENTITY_POOL
  gcpProvider.value = DEFAULT_GCP_WORKLOAD_IDENTITY_PROVIDER
  gcpPendingVerification.value = false
  gcpError.value = ''
  gcpVerifyError.value = null
}

const applyGcpIntegrationToForm = (integration) => {
  const config = integration?.config || {}

  gcpProjectId.value =
    config.project_id?.toString().trim() || gcpProjectId.value
  gcpServiceAccount.value =
    config.service_account_email?.toString().trim() ||
    integration?.account_identifier?.toString().trim() ||
    gcpServiceAccount.value
  gcpProjectNumber.value =
    config.workload_identity_project_number?.toString().trim() ||
    gcpProjectNumber.value
  gcpPool.value =
    config.workload_identity_pool?.toString().trim() || gcpPool.value
  gcpProvider.value =
    config.workload_identity_provider?.toString().trim() || gcpProvider.value
}

const persistAzurePendingState = () => {
  if (!projectId.value || !azureCorrelationId.value) return

  const payload = {
    tenantId: azureForm.tenantId?.trim() || '',
    clientId: azureForm.clientId?.trim() || '',
    subscriptionId: azureForm.subscriptionId?.trim() || '',
    resourceGroupName: azureForm.resourceGroupName?.trim() || '',
    dcfCorrelationId: azureCorrelationId.value,
    armClientId: azureClientId.value,
    issuer: azureIssuer.value,
    serviceAccountSubject: azureServiceAccountSubject.value
  }

  localStorage.setItem(getAzurePendingStorageKey(), JSON.stringify(payload))
}

const clearAzurePendingState = (projectKey = projectId.value) => {
  if (!projectKey) return
  localStorage.removeItem(getAzurePendingStorageKey(projectKey))
}

const restoreAzurePendingState = () => {
  if (!projectId.value) return false

  try {
    const raw = localStorage.getItem(getAzurePendingStorageKey())
    if (!raw) return false

    const parsed = JSON.parse(raw)

    azureForm.tenantId = parsed.tenantId || azureForm.tenantId
    azureForm.clientId = parsed.clientId || azureForm.clientId
    azureForm.subscriptionId = parsed.subscriptionId || azureForm.subscriptionId
    azureForm.resourceGroupName =
      parsed.resourceGroupName || azureForm.resourceGroupName
    azureCorrelationId.value =
      parsed.dcfCorrelationId || azureCorrelationId.value
    azureClientId.value = parsed.armClientId || azureClientId.value
    azureIssuer.value = parsed.issuer || azureIssuer.value
    azureServiceAccountSubject.value =
      parsed.serviceAccountSubject || azureServiceAccountSubject.value

    return true
  } catch (error) {
    console.error('Failed to restore Azure pending state', error)
    clearAzurePendingState()
    return false
  }
}

const syncAzureBucketState = () => {
  const bucketNameFromConfig =
    azureIntegrationConfig.value?.bucket_name?.toString().trim() || ''
  const storageAccountFromConfig =
    azureIntegrationConfig.value?.storage_account_name?.toString().trim() || ''

  Object.assign(storageConfig.Azure, {
    configured: bucketNameFromConfig.length > 0,
    bucketName: bucketNameFromConfig,
    storageAccountName: storageAccountFromConfig,
    checking: false
  })
}

const syncAwsBucketState = (integration) => {
  const config = integration?.config || {}
  const bucketNameFromConfig = config.bucket_name?.toString().trim() || ''
  const codebuildProjectFromConfig =
    config.codebuild_project?.toString().trim() ||
    config.codebuildProject?.toString().trim() ||
    ''
  const ecrRepositoryUriFromConfig =
    config.ecr_repository_uri?.toString().trim() ||
    config.ecrRepositoryUri?.toString().trim() ||
    ''
  const lambdaExecutionRoleArnFromConfig =
    config.lambda_execution_role_arn?.toString().trim() ||
    config.lambdaExecutionRoleArn?.toString().trim() ||
    ''
  const roleArnFromConfig =
    config.role_arn?.toString().trim() ||
    config.roleArn?.toString().trim() ||
    ''

  Object.assign(storageConfig.AWS, {
    configured:
      bucketNameFromConfig.length > 0 &&
      codebuildProjectFromConfig.length > 0 &&
      ecrRepositoryUriFromConfig.length > 0 &&
      lambdaExecutionRoleArnFromConfig.length > 0,
    bucketName: bucketNameFromConfig,
    region: config.region?.toString().trim() || '',
    roleArn: roleArnFromConfig,
    codebuildProject: codebuildProjectFromConfig,
    ecrRepositoryUri: ecrRepositoryUriFromConfig,
    lambdaExecutionRoleArn: lambdaExecutionRoleArnFromConfig,
    checking: false
  })
}

const buildAwsBucketOptions = () => ({
  codebuildProject: awsCodebuildProject.value.trim(),
  ecrRepositoryUri: awsEcrRepositoryUri.value.trim(),
  lambdaExecutionRoleArn: awsLambdaExecutionRoleArn.value.trim()
})

const validateAwsBucketInputs = () => {
  if (!awsCodebuildProject.value.trim()) {
    return 'CodeBuild project name is required'
  }
  if (!awsEcrRepositoryUri.value.trim()) {
    return 'ECR repository URI is required'
  }
  if (!awsLambdaExecutionRoleArn.value.trim()) {
    return 'Lambda execution role ARN is required'
  }
  return ''
}

const handleValidateBucket = async () => {
  const provider = activeProvider.value
  if (provider === 'AWS') {
    const validationError = validateAwsBucketInputs()
    if (validationError) {
      bucketError.value = validationError
      isValid.value = false
      return
    }
  }

  await checkBucket(
    projectId.value,
    provider.toLowerCase(),
    provider === 'AWS' ? buildAwsBucketOptions() : {}
  )
}

const loadProjectFromStorage = () => {
  if (!import.meta.client) return

  try {
    const savedProject = localStorage.getItem('project_created')
    if (!savedProject) return

    const parsed = JSON.parse(savedProject)

    projectId.value = parsed.id || parsed.uid || parsed.project_id || ''
    currentProject.value = parsed

    // ✅ ALWAYS start from project selection
    stepIndex.value = 0

  } catch (e) {
    console.error('Failed to load project from storage', e)
  }
}

const syncProjectContext = async () => {
  if (!currentProject.value || typeof currentProject.value !== 'object') return

  activeProvider.value = ''
  projectId.value =
    currentProject.value.id ||
    currentProject.value.uid ||
    currentProject.value.project_id ||
    ''

  if (!projectId.value) {
    resetCloudStatus()
    return
  }

  resetCloudStatus()
  await fetchIntegrations()
  await checkAzureResourcesStatus()
}

const goToIntegrationsDashboard = () => {
  activeProvider.value = ''
  stepIndex.value = 1
}

const resetCloudStatus = () => {
  cloudStatus.GCP = { connected: false, details: null }
  cloudStatus.AWS = { connected: false, details: null }
  cloudStatus.Azure = { connected: false, details: null }

  azureResourcesDeployed.value = false
  azurePendingVerification.value = false
  azureIntegrationConfig.value = null
  azureCorrelationId.value = ''
  azureClientId.value = ''
  azureIssuer.value = ''
  azureServiceAccountSubject.value = ''
  resetAllStorageConfigStates()
}

const syncStoredOrganization = () => {
  if (!import.meta.client) return

  storedOrganization.value =
    localStorage.getItem('current_organization') ||
    localStorage.getItem('organization_name') ||
    ''
}

const getStoredActiveTenantId = () => {
  if (!import.meta.client) return ''
  return localStorage.getItem('activeTenantId')?.trim() || ''
}

const activeTenantId = ref('')

const resetTenantScopedProjectState = () => {
  currentProject.value = ''
  projectId.value = ''
  projects.value = []
  resetCloudStatus()
}

const resolvedOrganization = computed(() => {
  const propOrganization =
    typeof props.organization === 'string' ? props.organization.trim() : ''
  const fallbackOrganization =
    typeof storedOrganization.value === 'string'
      ? storedOrganization.value.trim()
      : ''

  return propOrganization || fallbackOrganization || ''
})

const fetchIntegrations = async () => {
  const tenantHeaders = getTenantHeaders()
  if (!tenantHeaders || !projectId.value) return

  try {
    const response = await fetch(
      `${API_URL}/api/v1/projects/${projectId.value}/integrations`,
      {
        method: 'GET',
        headers: tenantHeaders
      }
    )

    if (!response.ok) return

    const data = await response.json()
    const integrations = data.integrations || []

    // 🔴 IMPORTANT: reset state before processing integrations
    cloudStatus.GCP = { connected: false, details: null }
    cloudStatus.AWS = { connected: false, details: null }
    cloudStatus.Azure = { connected: false, details: null }
    azurePendingVerification.value = false
    azureIntegrationConfig.value = null
    azureCorrelationId.value = ''
    azureClientId.value = ''
    azureIssuer.value = ''
    azureServiceAccountSubject.value = ''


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
      if (!isPlanProviderAllowed(key)) return

      if (key === 'GCP') {
        applyGcpIntegrationToForm(integration)
        gcpPendingVerification.value =
          integration.status === 'pending_verification'
      }

      if (key === 'Azure') {
        azureIntegrationConfig.value = integration.config || {}
        azureForm.tenantId = integration.config?.tenant_id || azureForm.tenantId
        azureForm.clientId = integration.config?.client_id || azureForm.clientId
        azureForm.subscriptionId =
          integration.config?.subscription_id || azureForm.subscriptionId
        azureForm.resourceGroupName =
          integration.config?.resource_group || azureForm.resourceGroupName
        azureCorrelationId.value =
          integration.config?.dcf_correlation_id || azureCorrelationId.value
        azureClientId.value =
          integration.config?.client_id || azureClientId.value
        azurePendingVerification.value =
          integration.status === 'pending_verification'
      }

      if (key === 'AWS') {
        syncAwsBucketState(integration)
      }

      if (integration.status === 'connected') {
        cloudStatus[key].connected = true
        cloudStatus[key].details = buildIntegrationDetails(key, integration)
      }
    })

    Object.keys(storageConfig).forEach((provider) => {
      if (!cloudStatus[provider]?.connected) {
        resetStorageConfigState(provider)
      }
    })

    if (azurePendingVerification.value) {
      restoreAzurePendingState()
    }

    if (cloudStatus.GCP.connected) {
      await initGcpStorageState()
    }

    if (cloudStatus.AWS.connected) {
      await fetchBucketConfig('AWS')
    }

  } catch (error) {
    console.error('Failed to fetch integrations:', error)
  }
}

/* -----------------------------------
   Watchers / Lifecycle
----------------------------------- */

onMounted(async () => {
  activeTenantId.value = getStoredActiveTenantId()
  window.addEventListener('storage', handleTenantContextChanged)
  window.addEventListener('dcf:active-tenant-changed', handleTenantContextChanged)

  loadProjectFromStorage()

  await fetchProjects()

  // Do NOT load integrations until project is selected
  resetCloudStatus()

  if (resolvedOrganization.value) {
    await fetchProjects(resolvedOrganization.value)
  }
})

onUnmounted(() => {
  if (!import.meta.client) return

  window.removeEventListener('storage', handleTenantContextChanged)
  window.removeEventListener('dcf:active-tenant-changed', handleTenantContextChanged)
})

const handleTenantContextChanged = async (event) => {
  if (
    event?.type === 'storage' &&
    ![
      'activeTenantId',
      'currentTenant',
      'current_organization',
      'organization_name',
      'backendAuthContext',
      'tenantMemberships'
    ].includes(event.key)
  ) {
    return
  }

  syncStoredOrganization()
  const nextTenantId = getStoredActiveTenantId()
  if (nextTenantId !== activeTenantId.value) {
    activeTenantId.value = nextTenantId
    resetTenantScopedProjectState()
  }

  if (resolvedOrganization.value) {
    await fetchProjects(resolvedOrganization.value)
  }
}

watch(
  [resolvedOrganization, storedOrganization],
  async ([newOrg]) => {
    if (!newOrg) return

    console.log("FETCHING PROJECTS FOR:", newOrg)
    await fetchProjects(newOrg)
  },
  { immediate: true }
)

watch(selectedProject, async (newProj) => {
  if (!newProj) {
    projectId.value = ''
    resetCloudStatus()
    return
  }

  projectId.value = getProjectValue(newProj)

  if (import.meta.client) {
    localStorage.setItem('project_created', JSON.stringify(newProj))
  }

  resetCloudStatus()
  await fetchIntegrations()
  await checkAzureResourcesStatus()
})

/* -----------------------------------
   Step Actions
----------------------------------- */
const nextStep = async () => {
  if (stepIndex.value === 0) {
    if (projectContinueLoading.value) return

    projectContinueLoading.value = true
    try {
      await syncProjectContext()
      stepIndex.value = 1
    } finally {
      projectContinueLoading.value = false
    }
    return
  }

  stepIndex.value++
}

const backStep = () => {
  if (stepIndex.value === 2 && activeProvider.value === 'Azure') {
    stepIndex.value = 1 // go to banner
    return
  }

  if (stepIndex.value === 1 && activeProvider.value === 'Azure') {
    activeProvider.value = '' // now go to cards
    return
  }

  if (stepIndex.value > 0) {
    stepIndex.value--
  }
}

/* -----------------------------------
   Cloud Connection Logic
----------------------------------- */
const handleCloudConnect = (provider) => {
  if (isPlanProviderComingSoon(provider)) {
    notify(`${provider} deployments are not available for this plan.`)
    return
  }

  if (!isPlanProviderAllowed(provider)) return

  if (provider === 'Azure') {

    // ✅ If already fully ready → stay on dashboard
    if (cloudStatus.Azure.connected && azureResourcesDeployed.value) {
      return
    }

    if (cloudStatus.Azure.connected) {
      activeProvider.value = 'Azure'
      stepIndex.value = 4
      return
    }

    if (azurePendingVerification.value) {
      activeProvider.value = 'Azure'
      stepIndex.value = 3
      return
    }

    activeProvider.value = 'Azure'
    stepIndex.value = 1
    return
  }

  if (provider === 'GCP') {
    activeProvider.value = 'GCP'
    stepIndex.value = 2 // setup step
    return
  }

  if (provider === 'AWS') {
    activeProvider.value = 'AWS'
    stepIndex.value = 2
    return
  }

  cloudStatus[provider].connected = true
  notify(`${provider} connected successfully!`)
  emit('connected', cloudStatus)
}

/* -----------------------------------
   GCP Integration Modal
----------------------------------- */
const openModal = (type) => {
  integrationMethod.value = type
  showModal.value = true
}
const proceedIntegration = () => {
  showModal.value = false
  stepIndex.value = 4
}

const openGcpBucketConfig = () => {
  activeProvider.value = 'GCP'
  gcpBucketName.value = storageConfig.GCP.bucketName || gcpBucketName.value
  gcpDeploymentRegion.value =
    storageConfig.GCP.region || gcpDeploymentRegion.value
  gcpArtifactRepository.value =
    storageConfig.GCP.artifactRepository || gcpArtifactRepository.value
  gcpRuntimeTarget.value =
    normalizeCurrentGcpRuntimeTarget(
      storageConfig.GCP.runtimeTarget || gcpRuntimeTarget.value
    )
  gcpServiceName.value =
    storageConfig.GCP.serviceName || gcpServiceName.value
  gcpNamespace.value = storageConfig.GCP.namespace || gcpNamespace.value || 'default'
  stepIndex.value = 7
}

const goToAzureVerifyStep = () => {
  if (cloudStatus.Azure.connected) {
    stepIndex.value = 4
    return
  }

  if (!azurePendingVerification.value && !azureCorrelationId.value) {
    azureError.value = 'Launch Azure setup first so we can save the onboarding session.'
    return
  }

  stepIndex.value = 3
}

/* -----------------------------------
   Azure Setup & Verify
----------------------------------- */
const launchAzureSetup = async () => {
  azureError.value = ''

  if (!projectId.value) {
    azureError.value = 'Project is not selected.'
    return
  }

  const requiredFields = ['tenantId', 'clientId', 'subscriptionId']
  for (const field of requiredFields) {
    if (!azureForm[field]?.toString().trim()) {
      azureError.value = 'Please fill in all Azure fields.'
      return
    }
  }

  const authHeader = getAuthHeader()
  if (!authHeader) {
    azureError.value = 'Authorization missing. Please log in again.'
    return
  }

  azureLoading.value = true
  // 🔥 Step 1: Call backend to generate portal link and store correlation ID
  try {
    const response = await fetch(
      `${API_URL}/api/v1/projects/${projectId.value}/integrations/azure/wif/register`,
      {
        method: 'POST',
        headers: getTenantHeaders(),
        body: JSON.stringify({
          tenantId: azureForm.tenantId.trim(),
          clientId: azureForm.clientId.trim(),
          subscriptionId: azureForm.subscriptionId.trim(),
          resourceGroupName: azureForm.resourceGroupName.trim()
        })
      }
    )

    const data = await response.json()
    console.log("REGISTER RESPONSE FULL:", data)
    if (!response.ok) {
      throw new Error(data.message || 'Failed to generate Azure portal link')
    }

    // 🔥 store correlation ID for step 2
    azureCorrelationId.value = data.dcfCorrelationId
    azureClientId.value = data.armParameters?.dcfClientId || ''
    azureIssuer.value = data.armParameters?.gkeOidcIssuer || ''
    azureServiceAccountSubject.value =
      data.armParameters?.gkeServiceAccountSubject || ''
    azurePendingVerification.value = true
    persistAzurePendingState()

    // 🔥 open portal link from backend
    window.open(data.portalUrl, '_blank')

    azureSetupOpened.value = true

  } catch (err) {
    azureError.value = err.message
  } finally {
    azureLoading.value = false
  }
}

const verifyAzureConnection = async () => {
  azureError.value = ''

  if (!projectId.value) {
    azureError.value = 'Project is not selected.'
    return
  }

  const authHeader = getAuthHeader()
  if (!authHeader) {
    azureError.value = 'Authorization missing. Please log in again.'
    return
  }

  azureLoading.value = true
  //
  try {
    const response = await fetch(
      `${API_URL}/api/v1/projects/${projectId.value}/integrations/azure/wif/verify`,
      {
        method: 'POST',
        headers: getTenantHeaders(),
        body: JSON.stringify({
          ...(azureForm.tenantId.trim()
            ? { tenantId: azureForm.tenantId.trim() }
            : {}),
          ...(azureForm.clientId.trim()
            ? { clientId: azureForm.clientId.trim() }
            : {}),
          ...(azureForm.subscriptionId.trim()
            ? { subscriptionId: azureForm.subscriptionId.trim() }
            : {}),
          ...(azureForm.resourceGroupName.trim()
            ? { resourceGroupName: azureForm.resourceGroupName.trim() }
            : {}),
          ...(azureCorrelationId.value
            ? { dcfCorrelationId: azureCorrelationId.value }
            : {})
        })
      }
    )

    const data = await response.json()

    if (!response.ok || data.success === false) {
      throw new Error(
        data.error ||
        data.message ||
        'Azure verification failed'
      )
    }

    const integration = data.integration || {}

    cloudStatus.Azure.connected = true
    cloudStatus.Azure.details = buildIntegrationDetails('Azure', integration)

    await fetchIntegrations()
    azurePendingVerification.value = false
    clearAzurePendingState()
    syncAzureBucketState()

    notify('Azure connected successfully!')
    emit('connected', cloudStatus)
    stepIndex.value = 4

  } catch (e) {
    azureError.value = e.message || 'Azure verification failed.'
  } finally {
    azureLoading.value = false
  }
}

const deployAzureResources = async () => {
  azureResourcesError.value = ''

  if (!projectId.value) {
    azureResourcesError.value = 'Project is not selected.'
    return
  }

  const authHeader = getAuthHeader()
  if (!authHeader) {
    azureResourcesError.value = 'Authorization missing.'
    return
  }

  azureResourcesLoading.value = true

  try {
    const response = await fetch(
      `${API_URL}/api/v1/projects/${projectId.value}/deploy/azure`,
      {
        method: 'POST',
        headers: getTenantHeaders(),
        body: JSON.stringify({
          tenantId: azureForm.tenantId,
          subscriptionId: azureForm.subscriptionId,
          resourceGroupName: azureForm.resourceGroupName
        })
      }
    )

    const data = await response.json()

    if (!response.ok) {
      throw new Error(data.message || 'Failed to deploy Azure resources')
    }

    azureResourcesDeployed.value = true
    notify('Azure resources deployed successfully!')

  } catch (error) {
    azureResourcesError.value = error.message
  } finally {
    azureResourcesLoading.value = false
  }
}

const verifyingResources = ref(false)
const verifyResourcesError = ref('')


const verifyAzureResources = async () => {
  verifyResourcesError.value = ''

  if (!projectId.value) {
    verifyResourcesError.value = 'Project not selected.'
    return
  }

  const authHeader = getAuthHeader()

  if (!authHeader) {
    verifyResourcesError.value = 'Authorization missing.'
    return
  }

  verifyingResources.value = true
  // Call backend to check if resources are deployed and accessible
  try {
    const response = await fetch(
      `${API_URL}/api/v1/projects/${projectId.value}/integrations/azure/resources/verify`,
      {
        method: 'GET',
        headers: getTenantHeaders()
      }
    )

    const data = await response.json()

    if (!response.ok) {
      throw new Error(data.message || 'Failed to verify Azure resources')
    }

    console.log("VERIFY RESPONSE:", data)

    if (data.resourcesReady === true) {
      azureResourcesDeployed.value = true
      notify('Azure resources verified successfully!')

      await fetchIntegrations()
      await fetchBucketConfig('Azure')

      // ✅ go back to dashboard
      goToIntegrationsDashboard()
    } else {
      notify('Required Azure resources are not fully deployed yet.')
    }

  } catch (error) {
    console.error(error)
    verifyResourcesError.value = 'Failed to verify Azure resources'
  } finally {
    verifyingResources.value = false
  }
}

watch(activeProvider, (provider) => {
  bucketName.value = getStorageConfigState(provider)?.bucketName || ''
  awsCodebuildProject.value =
    provider === 'AWS' ? storageConfig.AWS.codebuildProject || '' : ''
  isValid.value = false
  bucketError.value = ''

  //gcp
  gcpProjectId.value = ''
  gcpServiceAccount.value = ''
  gcpProjectNumber.value = ''
  gcpPool.value = ''
  gcpProvider.value = ''
  gcpPendingVerification.value = false
  gcpError.value = ''
})

watch(bucketName, () => {
  isValid.value = false
  bucketError.value = ''
})

watch([awsCodebuildProject, awsEcrRepositoryUri, awsLambdaExecutionRoleArn], () => {
  if (activeProvider.value === 'AWS') {
    isValid.value = false
    bucketError.value = ''
  }
})

const checkAzureResourcesStatus = async () => {
  if (!projectId.value) return

  const authHeader = getAuthHeader()
  if (!authHeader) return

  try {
    const response = await fetch(
      `${API_URL}/api/v1/projects/${projectId.value}/integrations/azure/resources/verify`,
      {
        method: 'GET',
        headers: getTenantHeaders()
      }
    )

    if (!response.ok) return

    const data = await response.json()

    if (data.resourcesReady === true) {
      azureResourcesDeployed.value = true

      await fetchBucketConfig('Azure')

      // ✅ stay on dashboard
      goToIntegrationsDashboard()
    }

  } catch (err) {
    console.error("Failed to check Azure resource status", err)
  }
}

const deployAzureResourcesAutomatically = async () => {

  try {

    if (!azureDeploymentRegion.value) {
      notify("Please enter an Azure region.")
      return
    }

    if (!projectId.value) {
      notify("Project not selected.")
      return
    }

    const authHeader = getAuthHeader()

    if (!authHeader) {
      notify("Authorization missing.")
      return
    }

    azureResourcesLoading.value = true

    const response = await fetch(
      `${API_URL}/api/v1/projects/${projectId.value}/integrations/azure/resources/template`,
      {
        method: "POST",
        headers: getTenantHeaders(),
        body: JSON.stringify({
          tenantId: azureForm.tenantId,
          subscriptionId: azureForm.subscriptionId,
          resourceGroupName: azureForm.resourceGroupName,
          location: azureDeploymentRegion.value
        })
      }
    )

    const data = await response.json()

    if (!response.ok) {
      throw new Error(data.message || "Failed to generate Azure deployment link")
    }

    if (!data.portalUrl) {
      throw new Error("Backend did not return portalUrl")
    }

    // 🚀 Open Azure portal deployment
    window.open(data.portalUrl, "_blank")

  } catch (err) {

    console.error(err)
    notify(err.message || "Failed to deploy Azure resources")

  } finally {

    azureResourcesLoading.value = false

  }

}

const handleSaveBucket = async () => {
  const provider = activeProvider.value
  if (provider === 'AWS') {
    const validationError = validateAwsBucketInputs()
    if (validationError) {
      bucketError.value = validationError
      return
    }
  }

  const success = await saveBucket(
    projectId.value,
    provider.toLowerCase(),
    provider === 'AWS' ? buildAwsBucketOptions() : {}
  )

  if (success) {
    const state = getStorageConfigState(provider)
    notify('Storage configured successfully 🎉')

    if (provider === 'Azure') {
      azureIntegrationConfig.value = {
        ...(azureIntegrationConfig.value || {}),
        bucket_name: bucketName.value.trim()
      }
    }

    if (state) {
      state.configured = true
      state.bucketName = bucketName.value.trim()
      state.storageAccountName =
        provider === 'Azure'
          ? getConfiguredStorageAccount('Azure')
          : ''
      if (provider === 'AWS') {
        state.codebuildProject = awsCodebuildProject.value.trim()
        state.ecrRepositoryUri = awsEcrRepositoryUri.value.trim()
        state.lambdaExecutionRoleArn = awsLambdaExecutionRoleArn.value.trim()
      }
      state.checking = false
    }

    // ✅ go back to dashboard
    goToIntegrationsDashboard()
  }
}

const openBucketConfig = (provider = 'Azure') => {
  if (isPlanProviderComingSoon(provider)) {
    notify(`${provider} deployments are not available for this plan.`)
    return
  }

  if (provider === 'GCP') {
    openGcpBucketConfig()
    return
  }

  activeProvider.value = provider
  if (provider === 'Azure') {
    bucketName.value = storageConfig.Azure.bucketName || bucketName.value
  }
  if (provider === 'AWS') {
    bucketName.value = storageConfig.AWS.bucketName || bucketName.value
    awsCodebuildProject.value =
      storageConfig.AWS.codebuildProject || awsCodebuildProject.value
    awsEcrRepositoryUri.value =
      storageConfig.AWS.ecrRepositoryUri || awsEcrRepositoryUri.value
    awsLambdaExecutionRoleArn.value =
      storageConfig.AWS.lambdaExecutionRoleArn || awsLambdaExecutionRoleArn.value
  }
  stepIndex.value = 5
}

const fetchBucketConfig = async (provider) => {
  if (!projectId.value || !supportsStorageConfig(provider)) return

  const authHeader = getAuthHeader()
  if (!authHeader) return

  const state = getStorageConfigState(provider)
  if (!state) return

  state.checking = true

  try {
    const response = await fetch(
      `${API_URL}/api/v1/projects/${projectId.value}/integrations/${provider.toLowerCase()}/bucket/config`,
      {
        method: 'GET',
        headers: getTenantHeaders()
      }
    )

    const data = await response.json()

    if (!response.ok) {
      throw new Error(data.message || 'Failed to fetch bucket config')
    }

    // 🛑 Don't override if we just saved locally
    if (!state.configured) {
      Object.assign(state, {
        configured: data.configured === true,
        bucketName: data.bucketName || '',
        storageAccountName: data.storageAccountName || '',
        region: data.region || state.region || '',
        roleArn: data.roleArn || state.roleArn || '',
        codebuildProject: data.codebuildProject || '',
        ecrRepositoryUri: data.ecrRepositoryUri || '',
        lambdaExecutionRoleArn: data.lambdaExecutionRoleArn || '',
        checking: false
      })
    }

  } catch (err) {
    console.error(`Bucket config fetch failed for ${provider}:`, err)

    // ❗ SAFETY: don't break UI
    Object.assign(state, createStorageConfigState())
  } finally {
    state.checking = false
  }
}

const fetchGcpBucketConfig = async () => {
  if (!projectId.value) return

  const authHeader = getAuthHeader()
  if (!authHeader) return

  gcpBucketLoading.value = true

  try {
    const response = await fetch(
      `${API_URL}/api/v1/projects/${projectId.value}/integrations/gcp/bucket/config`,
      {
        method: 'GET',
        headers: getTenantHeaders()
      }
    )

    const data = await response.json()

    if (!response.ok) {
      throw new Error(data.message || 'Failed to fetch GCP bucket config')
    }

    // ✅ SAME AS AZURE (single source of truth)
    const config = normalizeGcpDeploymentConfig(data, {
      allowGke: allowGkeRuntimeTarget.value
    })
    const isConfigured = isCompleteGcpDeploymentConfig(config, {
      allowGke: allowGkeRuntimeTarget.value
    })

    // 🛑 Only update if not already configured locally
    if (!storageConfig.GCP.configured) {
      Object.assign(storageConfig.GCP, {
        configured: isConfigured,
        bucketName: config.bucketName,
        region: config.region,
        artifactRepository: config.artifactRepository,
        runtimeTarget: config.runtimeTarget,
        serviceName: config.serviceName,
        namespace: config.namespace,
        storageAccountName: '',
        checking: false
      })
    }

    gcpBucketConfigured.value = isConfigured
    gcpBucketName.value = config.bucketName
    gcpDeploymentRegion.value = config.region
    gcpArtifactRepository.value = config.artifactRepository
    gcpRuntimeTarget.value = config.runtimeTarget
    gcpServiceName.value = config.serviceName
    gcpNamespace.value = config.namespace

    // 🔥 OPTIONAL: soft validation (non-blocking)
    if (config.bucketName) {
      validateGcpBucketAccess(config.bucketName)
    }

  } catch (err) {
    console.error('GCP bucket config fetch failed:', err)

    // 🛑 DO NOT RESET if already configured (same as Azure behavior)
    if (!storageConfig.GCP.configured) {
      Object.assign(storageConfig.GCP, createStorageConfigState())
      gcpBucketConfigured.value = false
    }
  } finally {
    gcpBucketLoading.value = false
  }
}

const validateGcpBucketAccess = async (bucket) => {
  try {
    const authHeader = getAuthHeader()
    if (!authHeader) return

    const res = await fetch(
      `${API_URL}/api/v1/projects/${projectId.value}/integrations/gcp/bucket/check?bucketName=${encodeURIComponent(bucket)}`,
      {
        method: 'GET',
        headers: getTenantHeaders()
      }
    )

    const data = await res.json()

    if (!(data.exists && data.accessible)) {
      console.warn("⚠️ GCP bucket not accessible anymore")

      // optional: downgrade state
      Object.assign(storageConfig.GCP, {
        configured: false,
        bucketName: '',
        storageAccountName: ''
      })
    }

  } catch (err) {
    console.warn("GCP validation skipped", err)
  }
}

const fetchConnectedBucketConfigs = async () => {
  const providers = Object.keys(visibleCloudStatus.value).filter((provider) => {
    return visibleCloudStatus.value[provider]?.connected && supportsStorageConfig(provider)
  })

  await Promise.all(
    providers.map((provider) => {
      if (provider === 'GCP') {
        return fetchGcpBucketConfig()
      }
      return fetchBucketConfig(provider)
    })
  )
}

const downloadAzureResourcesTemplate = async () => {

  try {

    if (!azureDeploymentRegion.value) {
      notify("Please enter an Azure region first.")
      return
    }

    // 1️⃣ fetch template
    const templateUrl =
      window.location.origin +
      "/azure/resources_arm.json?v=" +
      Date.now()

    const response = await fetch(templateUrl)

    if (!response.ok) {
      throw new Error("Failed to fetch ARM template")
    }

    const templateJson = await response.json()

    // 2️⃣ inject region
    if (templateJson.parameters?.location) {
      templateJson.parameters.location.defaultValue =
        azureDeploymentRegion.value
    }

    // 3️⃣ create download file
    const blob = new Blob(
      [JSON.stringify(templateJson, null, 2)],
      { type: "application/json" }
    )

    const url = URL.createObjectURL(blob)

    const a = document.createElement("a")
    a.href = url
    a.download = "dcf-azure-resources-arm.json"
    a.click()

    URL.revokeObjectURL(url)

    notify("ARM template downloaded with selected region.")

  } catch (err) {

    console.error(err)
    notify("Failed to download ARM template.")

  }

}

const gcpProjectNumber = ref('')
const gcpPool = ref(DEFAULT_GCP_WORKLOAD_IDENTITY_POOL)
const gcpProvider = ref(DEFAULT_GCP_WORKLOAD_IDENTITY_PROVIDER)

const gcpFixState = computed(() => {
  return resolveGcpWifFixState({
    apiBaseUrl: API_URL,
    serviceAccountEmail: gcpServiceAccount.value,
    projectNumber: gcpProjectNumber.value,
    pool: gcpPool.value,
    errorPayload: gcpVerifyError.value
  })
})

const gcpSetupState = computed(() => {
  return buildGcpCustomerSetupState({
    apiBaseUrl: API_URL,
    gcpProjectId: gcpProjectId.value,
    serviceAccountEmail: gcpServiceAccount.value,
    projectNumber: gcpProjectNumber.value,
    pool: gcpPool.value,
    provider: gcpProvider.value
  })
})

const showGcpFixState = computed(() => {
  return Boolean(gcpError.value || gcpVerifyError.value)
})

/* -----------------------------------
   GCP Config (Mocked API)
----------------------------------- */
const connectGCP = async () => {
  gcpError.value = ''
  gcpVerifyError.value = null

  if (
    !gcpProjectId.value.trim() ||
    !gcpServiceAccount.value.trim() ||
    !gcpProjectNumber.value.trim() ||
    !gcpPool.value.trim() ||
    !gcpProvider.value.trim()
  ) {
    notify('Please fill all GCP workload identity fields before saving.')
    return
  }

  const authHeader = getAuthHeader()
  if (!authHeader) {
    notify('Authorization missing')
    return
  }

  gcpLoading.value = true

  try {
    const payload = buildGcpWifPayload()

    const res = await fetch(
      `${API_URL}/api/v1/projects/${projectId.value}/integrations/gcp/wif/connect`,
      {
        method: 'POST',
        headers: getTenantHeaders(),
        body: JSON.stringify(payload)
      }
    )

    const data = await res.json()

    if (!res.ok) {
      throw new Error(data.message || 'Failed to save GCP config')
    }

    gcpPendingVerification.value = true
    notify('GCP config saved. Now verify.')

  } catch (err) {
    gcpError.value = err.message
  } finally {
    gcpLoading.value = false
  }
}

const verifyGCP = async () => {
  gcpError.value = ''
  gcpVerifyError.value = null

  const authHeader = getAuthHeader()
  if (!authHeader) {
    notify('Authorization missing')
    return
  }

  if (
    !gcpProjectId.value.trim() ||
    !gcpServiceAccount.value.trim() ||
    !gcpProjectNumber.value.trim() ||
    !gcpPool.value.trim() ||
    !gcpProvider.value.trim()
  ) {
    notify('Please fill all GCP workload identity fields before verifying.')
    return
  }

  gcpLoading.value = true

  try {
    const payload = buildGcpWifPayload()

    console.log("GCP VERIFY PAYLOAD:", payload)

    const response = await fetch(
      `${API_URL}/api/v1/projects/${projectId.value}/integrations/gcp/wif/verify`,
      {
        method: 'POST',
        headers: getTenantHeaders(),
        body: JSON.stringify(payload)
      }
    )

    const data = await response.json() // ✅ FIXED

    if (!response.ok || data.success === false) {
      gcpVerifyError.value = data && typeof data === 'object' ? data : {}
      gcpError.value = data?.error || data?.message || 'Verification failed'
      return
    }

    const integration = data.integration || {}

    cloudStatus.GCP.connected = true
    cloudStatus.GCP.details = buildIntegrationDetails('GCP', integration)

    await fetchIntegrations()

    notify('GCP connected successfully!')
    emit('connected', cloudStatus)

    goToIntegrationsDashboard()

  } catch (err) {
    gcpError.value = err.message || 'Verification failed'

    // 👇 Detect IAM impersonation error
  } finally {
    gcpLoading.value = false
  }
}

const buildGcpWifPayload = () => ({
  gcpProjectId: gcpProjectId.value.trim(),
  serviceAccountEmail: gcpServiceAccount.value.trim(),
  workloadIdentityProjectNumber: gcpProjectNumber.value.trim(),
  workloadIdentityPool: gcpPool.value.trim(),
  workloadIdentityProvider: gcpProvider.value.trim()
})

/* -----------------------------------
   Disconnect Cloud (Mocked)
----------------------------------- */
const confirmDisconnect = async () => {
  if (!projectId.value) {
    notify('Project not selected.')
    return
  }

  const authHeader = getAuthHeader()
  if (!authHeader) {
    notify('Authorization missing. Please log in again.')
    return
  }

  disconnectLoading.value = true

  try {
    const providerKey = providerToDisconnect.value.toLowerCase()

    const response = await fetch(
      `${API_URL}/api/v1/projects/${projectId.value}/integrations/${providerKey}`,
      {
        method: 'DELETE',
        headers: getTenantHeaders()
      }
    )

    const data = await response.json()

    if (!response.ok) {
      throw new Error(data.message || 'Failed to disconnect integration')
    }

    cloudStatus[providerToDisconnect.value].connected = false
    cloudStatus[providerToDisconnect.value].details = null
    if (providerToDisconnect.value === 'Azure') {
      azurePendingVerification.value = false
      azureIntegrationConfig.value = null
      azureCorrelationId.value = ''
      azureClientId.value = ''
      azureIssuer.value = ''
      azureServiceAccountSubject.value = ''
      clearAzurePendingState()
    }

    if (supportsStorageConfig(providerToDisconnect.value)) {
      resetStorageConfigState(providerToDisconnect.value)
    }

    notify(`${providerToDisconnect.value} disconnected successfully!`)

    showDisconnectModal.value = false
    providerToDisconnect.value = ''

  } catch (error) {
    notify(`Error: ${error.message}`)
  } finally {
    disconnectLoading.value = false
  }
}

const gcpHasValidated = ref(false)

const handleGcpValidate = async () => {
  gcpHasValidated.value = false

  const ok = await checkGcpBucket()

  if (ok) {
    gcpHasValidated.value = true
  }
}

const checkGcpBucket = async () => {
  gcpBucketError.value = ''

  if (!gcpBucketName.value.trim()) {
    gcpBucketError.value = 'Bucket name is required'
    return false
  }

  const authHeader = getAuthHeader()
  if (!authHeader) {
    gcpBucketError.value = 'Authorization missing'
    return false
  }

  gcpBucketLoading.value = true

  try {
    const res = await fetch(
      `${API_URL}/api/v1/projects/${projectId.value}/integrations/gcp/bucket/check?bucketName=${encodeURIComponent(gcpBucketName.value.trim())}`,
      {
        method: 'GET',
        headers: getTenantHeaders()
      }
    )

    const data = await res.json()

    // 🔥 CASE 1: Bucket does NOT exist
    if (data.exists === false) {
      throw new Error(
        `${gcpBucketName.value} bucket doesn't exist in your account. Please create it first or use a different bucket.`
      )
    }

    // 🔥 CASE 2: Exists but NOT accessible (IAM issue)
    if (data.exists === true && data.accessible === false) {
      throw new Error(
        `Bucket exists but is not accessible. Please check IAM permissions for this bucket.`
      )
    }

    // 🔥 CASE 3: Fully valid
    const check = data.check || {}

    if (check.exists === false) {
      throw new Error('Bucket does not exist')
    }

    if (check.exists === true && check.accessible === false) {
      throw new Error('Bucket exists but is not accessible')
    }

    if (check.exists && check.accessible) {
      return true
    }

    // fallback
    throw new Error(check.message || data.message || 'Bucket validation failed')

  } catch (err) {
    gcpBucketError.value = err.message
    return false
  } finally {
    gcpBucketLoading.value = false
  }
}

const saveGcpBucket = async () => {
  gcpBucketError.value = ''

  const normalizedBucketName = gcpBucketName.value.trim()
  const normalizedRegion = gcpDeploymentRegion.value.trim()
  const normalizedArtifactRepository = gcpArtifactRepository.value.trim()
  const normalizedRuntimeTarget = normalizeCurrentGcpRuntimeTarget(gcpRuntimeTarget.value)
  const normalizedServiceName = gcpServiceName.value.trim()
  const normalizedNamespace = gcpNamespace.value.trim() || 'default'

  gcpBucketName.value = normalizedBucketName
  gcpDeploymentRegion.value = normalizedRegion
  gcpArtifactRepository.value = normalizedArtifactRepository
  gcpRuntimeTarget.value = normalizedRuntimeTarget
  gcpServiceName.value = normalizedServiceName
  gcpNamespace.value = normalizedNamespace

  if (!normalizedRegion) {
    gcpBucketError.value = 'GCP region is required'
    return
  }

  if (!normalizedArtifactRepository) {
    gcpBucketError.value = 'Artifact Registry repository is required'
    return
  }

  if (!normalizedRuntimeTarget) {
    gcpBucketError.value = 'Runtime target is required'
    return
  }

  if (normalizedRuntimeTarget === 'gke' && !normalizedNamespace) {
    gcpBucketError.value = 'Kubernetes namespace is required for GKE'
    return
  }

  const ok = await checkGcpBucket()
  if (!ok) return

  const authHeader = getAuthHeader()
  if (!authHeader) {
    notify('Authorization missing')
    return
  }

  gcpBucketLoading.value = true

  try {
    const res = await fetch(
      `${API_URL}/api/v1/projects/${projectId.value}/integrations/gcp/bucket/config`,
      {
        method: 'POST',
        headers: getTenantHeaders(),
        body: JSON.stringify({
          bucketName: normalizedBucketName,
          region: normalizedRegion,
          artifactRepository: normalizedArtifactRepository,
          runtimeTarget: normalizedRuntimeTarget,
          serviceName: normalizedServiceName,
          namespace: normalizedNamespace
        })
      }
    )

    const data = await res.json()

    if (!res.ok) {
      throw new Error(data.message || 'Failed to save bucket')
    }

    Object.assign(storageConfig.GCP, {
      configured: true,
      bucketName: normalizedBucketName,
      region: normalizedRegion,
      artifactRepository: normalizedArtifactRepository,
      runtimeTarget: normalizedRuntimeTarget,
      serviceName: normalizedServiceName,
      namespace: normalizedNamespace,
      storageAccountName: '',
      checking: false
    })

    gcpBucketConfigured.value = true

    notify('GCS bucket configuration saved')

    goToIntegrationsDashboard()

  } catch (err) {
    gcpBucketError.value = err.message
  } finally {
    gcpBucketLoading.value = false
  }
}

const initGcpStorageState = async () => {
  if (!projectId.value) return

  const authHeader = getAuthHeader()
  if (!authHeader) return

  try {
    const res = await fetch(
      `${API_URL}/api/v1/projects/${projectId.value}/integrations/gcp/bucket/config`,
      {
        headers: getTenantHeaders()
      }
    )

    const data = await res.json()

    if (!res.ok) throw new Error()

    const config = normalizeGcpDeploymentConfig(data, {
      allowGke: allowGkeRuntimeTarget.value
    })
    const bucket = config.bucketName
    const completeConfig = isCompleteGcpDeploymentConfig(config, {
      allowGke: allowGkeRuntimeTarget.value
    })

    if (!bucket) {
      Object.assign(storageConfig.GCP, {
        configured: false,
        bucketName: '',
        region: config.region,
        artifactRepository: config.artifactRepository,
        runtimeTarget: config.runtimeTarget,
        serviceName: config.serviceName,
        namespace: config.namespace
      })
      return
    }

    const isValid = await checkGcpBucketSilently(bucket)

    if (!isValid) {
      Object.assign(storageConfig.GCP, {
        configured: false,
        bucketName: '',
        region: config.region,
        artifactRepository: config.artifactRepository,
        runtimeTarget: config.runtimeTarget,
        serviceName: config.serviceName,
        namespace: config.namespace
      })
      return
    }

    Object.assign(storageConfig.GCP, {
      configured: completeConfig,
      bucketName: bucket,
      region: config.region,
      artifactRepository: config.artifactRepository,
      runtimeTarget: config.runtimeTarget,
      serviceName: config.serviceName,
      namespace: config.namespace,
      checking: false
    })
    gcpBucketName.value = bucket
    gcpDeploymentRegion.value = config.region
    gcpArtifactRepository.value = config.artifactRepository
    gcpRuntimeTarget.value = config.runtimeTarget
    gcpServiceName.value = config.serviceName
    gcpNamespace.value = config.namespace

  } catch (err) {
    console.error("GCP init failed", err)

    Object.assign(storageConfig.GCP, {
      configured: false,
      bucketName: '',
      region: '',
      artifactRepository: '',
      runtimeTarget: 'cloud_run',
      serviceName: '',
      namespace: 'default'
    })
  }
}

const checkGcpBucketSilently = async (bucket) => {
  try {
    const authHeader = getAuthHeader()
    if (!authHeader) return false

    const res = await fetch(
      `${API_URL}/api/v1/projects/${projectId.value}/integrations/gcp/bucket/check?bucketName=${encodeURIComponent(bucket)}`,
      {
        method: 'GET',
        headers: getTenantHeaders()
      }
    )

    const data = await res.json()

    const exists = data.exists ?? data.check?.exists
    const accessible = data.accessible ?? data.check?.accessible

    return exists && accessible

  } catch (err) {
    return false
  }
}

watch(gcpBucketName, () => {
  gcpBucketError.value = ''
  gcpHasValidated.value = false   // ✅ reset
})

async function fetchProjects(organization = resolvedOrganization.value) {
  const org =
    typeof organization === 'string' ? organization.trim() : ''

  if (!org) {
    console.warn('EntIntegrations: skipping projects API call because organization is missing.')
    return
  }

  if (!import.meta.client) return

  console.debug('EntIntegrations organization:', org)
  console.debug('EntIntegrations projects API URL:', `${API_URL}/api/v1/projects-list/${org}`)

  const tenantHeaders = getTenantHeaders()
  if (!tenantHeaders) {
    projectsError.value = 'Authorization missing. Please log in again.'
    return
  }

  projectsLoading.value = true
  projectsError.value = ''
  //
  try {
    const res = await axios.get(
      `${API_URL}/api/v1/projects-list/${encodeURIComponent(org)}`,
      {
        headers: tenantHeaders
      }
    )

    const responseData = res.data
    const projectList = extractProjectsFromResponse(responseData)

    projects.value = projectList

    if (!projectList.length) {
      currentProject.value = ''
      return
    }
    //
    const hasCurrentProject = projectList.some((project) => {
      return getProjectValue(project) === currentProject.value
    })

    if (!hasCurrentProject) {
      const firstProject = projectList[0]
      currentProject.value = getProjectValue(firstProject)
    }

    if (projectId.value) {
      const matchingProject = projects.value.find((project) => {
        const candidateId = project.id || project.uid || project.project_id
        return candidateId === projectId.value
      })

      if (matchingProject) {
        currentProject.value = matchingProject
      }
    }

  } catch (error) {
    console.error(error)
    projectsError.value =
      error.response?.data?.error?.message ||
      error.response?.data?.message ||
      'Failed to load projects.'
  } finally {
    projectsLoading.value = false
  }
}

const openDisconnectModal = (provider) => {
  providerToDisconnect.value = provider
  showDisconnectModal.value = true
}

const handleAwsOidcVerified = async () => {
  await fetchIntegrations()
  notify('AWS connected successfully!')
  emit('connected', cloudStatus)
}

const closeAwsOidcFlow = async () => {
  await fetchIntegrations()
  goToIntegrationsDashboard()
}

const downloadInjectedArmTemplate = async () => {
  try {
    if (
      !azureClientId.value ||
      !azureCorrelationId.value ||
      !azureIssuer.value ||
      !azureServiceAccountSubject.value
    ) {
      notify('Please launch Azure setup first.')
      return
    }

    // 1️⃣ Fetch static template
    const templateUrl =
      window.location.origin +
      '/azure/bootstrap_arm.json?v=' +
      Date.now()

    const response = await fetch(templateUrl)

    if (!response.ok) {
      throw new Error('Failed to fetch ARM template')
    }

    const templateJson = await response.json()

    // 2️⃣ Inject values into parameters
    if (templateJson.parameters?.dcfClientId) {
      templateJson.parameters.dcfClientId.defaultValue =
        azureClientId.value
    }

    if (templateJson.parameters?.dcfCorrelationId) {
      templateJson.parameters.dcfCorrelationId.defaultValue =
        azureCorrelationId.value
    }
    //
    if (templateJson.parameters?.gkeOidcIssuer) {
      templateJson.parameters.gkeOidcIssuer.defaultValue =
        azureIssuer.value
    }

    if (templateJson.parameters?.gkeServiceAccountSubject) {
      templateJson.parameters.gkeServiceAccountSubject.defaultValue =
        azureServiceAccountSubject.value
    }

    // Optional: lock fields so Azure doesn't prompt
    // (Azure hides parameter if defaultValue exists and no allowedValues restriction)

    // 3️⃣ Create downloadable file
    const blob = new Blob(
      [JSON.stringify(templateJson, null, 2)],
      { type: 'application/json' }
    )

    const url = URL.createObjectURL(blob)
    const a = document.createElement('a')
    a.href = url
    a.download = 'dcf-azure-bootstrap-arm-injected.json'
    a.click()

    URL.revokeObjectURL(url)

    notify('Injected ARM template downloaded successfully.')

  } catch (err) {
    notify(`Error: ${err.message}`)
  }
}

const proceedAzureConnect = () => {
  localStorage.setItem('azureConnectIntroSeen', 'true')
  showAzureIntroModal.value = false
  handleCloudConnect('Azure')
}

</script>

<template>
  <div class="pt-40 bg-gray-50 min-h-screen">

    <!-- Azure Step Progress -->
    <div v-if="activeProvider === 'Azure'" class="max-w-4xl mx-auto mb-8">
      <div class="flex items-center justify-between text-sm text-gray-500">

        <div :class="stepIndex >= 1 ? 'text-[#42389E] font-semibold' : ''">
          1. Prerequisites
        </div>

        <div class="flex-1 h-[1px] bg-gray-300 mx-2"></div>

        <div :class="stepIndex >= 2 ? 'text-[#42389E] font-semibold' : ''">
          2. Azure Details
        </div>

        <div class="flex-1 h-[1px] bg-gray-300 mx-2"></div>

        <div :class="stepIndex >= 3 ? 'text-[#42389E] font-semibold' : ''">
          3. Verify Identity
        </div>

        <div class="flex-1 h-[1px] bg-gray-300 mx-2"></div>

        <div :class="stepIndex >= 4 ? 'text-[#42389E] font-semibold' : ''">
          4. Deploy Infrastructure
        </div>

      </div>

      <br />

      <!-- 🔥 Azure Prerequisite Banner -->
      <div v-if="activeProvider === 'Azure' && stepIndex === 1"
        class="max-w-4xl mx-auto mb-4 bg-blue-50 border border-blue-200 rounded-lg p-4 text-sm">
        <div class="font-semibold text-blue-800 mb-2">
          ⚠️ Required Azure Setup (Do this first)
        </div>

        <p class="text-blue-700 mb-3">
          Before continuing, you must create an Azure App Registration (Service Principal),
          configure Workload Identity Federation, and assign required permissions.
        </p>

        <ol class="list-decimal pl-5 space-y-3 text-blue-700">

          <li>
            Go to <strong>Azure Portal → App Registrations → New Registration</strong>
          </li>

          <li>
            Create the app:
            <ul class="list-disc pl-5 mt-1">
              <li><strong>Name:</strong> Anything (e.g. <code>dcf-app</code>)</li>
              <li><strong>Account Type:</strong> Single tenant</li>
              <li><strong>Redirect URI:</strong> Leave empty</li>
            </ul>
          </li>

          <li>
            After creating, copy:
            <ul class="list-disc pl-5 mt-1">
              <li><strong>Application (Client) ID</strong> → paste in DCF</li>
              <li><strong>Tenant ID</strong> → paste in DCF</li>
            </ul>
          </li>

          <li>
            Go to <strong>Certificates & Secrets → Federated Credentials → Add Credential</strong>
          </li>

          <li>
            Fill the Azure form EXACTLY like this:

            <div class="mt-2 bg-white border rounded-md p-3 text-xs space-y-2 font-mono">

              <div>
                <strong>Scenario:</strong> Kubernetes accessing Azure resources
              </div>

              <div>
                <strong>Cluster issuer URL:</strong><br />
                https://container.googleapis.com/v1/projects/aortem-prod/locations/us-central1/clusters/aortem-infrastructure-core-new
              </div>

              <div>
                <strong>Namespace:</strong><br />
                dartcloudfunctions-prod
              </div>

              <div>
                <strong>Service account name:</strong><br />
                flux-system-dartcloudfunctions-prod
              </div>

            </div>
          </li>

          <li>
            Azure will automatically generate:
            <ul class="list-disc pl-5 mt-1">
              <li><strong>Subject identifier</strong> → do not edit</li>
            </ul>
          </li>

          <!-- 🔥 UPDATED SECTION: REQUIRED PERMISSIONS -->
          <li>
            Assign required permissions:

            <ul class="list-disc pl-5 mt-2 space-y-2">

              <li>
                <strong>Resource Group:</strong> Contributor role
              </li>

              <li>
                <strong>Storage Account:</strong> Storage Blob Data Contributor<br />
                <span class="text-xs text-blue-600">
                  (Required for DCF to access your blob containers)
                </span>
              </li>

              <li>
                <strong>Azure Container Registry (ACR):</strong>
                <ul class="list-disc pl-5 mt-1">

                  <li>
                    <strong>AcrPush (for DCF)</strong><br />
                    <span class="text-xs text-blue-600">
                      Required so DCF can build and push your function image
                    </span>
                  </li>

                  <li>
                    <strong>AcrPull (for App Service)</strong> OR enable admin access<br />
                    <span class="text-xs text-blue-600">
                      Required so your deployed app can pull the image at runtime
                    </span>
                  </li>

                </ul>

                <span class="text-xs text-red-600">
                  ⚠️ Missing AcrPull → deployment succeeds but app shows "Application Error"
                </span>
              </li>

            </ul>
          </li>

          <!-- 🔥 NEW CLARITY BLOCK -->
          <li>
            <div class="mt-2 bg-purple-50 border border-purple-200 rounded-md p-3 text-xs text-purple-800">
              <strong>Who gets which role?</strong><br /><br />

              • <strong>DCF (Service Principal / WIF)</strong> → Contributor + Storage + AcrPush<br />
              • <strong>App Service</strong> → AcrPull<br /><br />

              This separation is required for secure deployments.
            </div>
          </li>

          <!-- 🔥 WARNING BLOCK -->
          <li>
            <div class="mt-2 bg-yellow-50 border border-yellow-200 rounded-md p-3 text-xs text-yellow-800">
              <strong>Important:</strong><br />
              Azure Container Registry is private by default. Your App Service must have permission
              to pull the image. If this is not configured, you may see:
              <br /><br />
              <code>unauthorized: authentication required</code>
              <br /><br />
              and your deployed app will not start.
            </div>
          </li>

          <li>
            Click <strong>Save</strong>, then return here and continue.
          </li>

        </ol>
        <div class="mt-4 flex justify-between">

          <!-- 🔙 Back Button -->
          <button @click="backStep" class="px-6 py-2 border border-gray-300 text-gray-700 rounded-md hover:bg-gray-100">
            Back
          </button>

          <!-- ➡️ Continue Button -->
          <button @click="stepIndex = 2" class="px-6 py-2 bg-[#42389E] text-white rounded-md hover:opacity-90">
            Continue
          </button>

        </div>
      </div>
    </div>

    <!-- Toast -->
    <transition name="fade">
      <div v-if="toastVisible" :class="{
        'bg-emerald-600': !toastText.includes('Error'),
        'bg-rose-600': toastText.includes('Error')
      }" class="fixed top-6 right-6 text-white px-4 py-2 rounded-md shadow z-50 text-sm">
        {{ toastText }}
      </div>
    </transition>

    <!-- ================= STEP 0 ================= -->
    <div v-if="stepIndex === 0" class="max-w-lg mx-auto bg-white border border-gray-200 rounded-lg p-6">
      <h2 class="text-xl font-semibold text-gray-800 mb-2">
        Select Project
      </h2>
      <p class="text-sm text-gray-500 mb-4">
        Choose the project you want to connect.
      </p>

      <select v-model="currentProject" data-testid="project-select"
        class="w-full border border-gray-300 rounded-md px-3 py-2 mb-4 focus:outline-none focus:ring-2 focus:ring-[#42389E]">
        <option disabled value="">Select a project</option>

        <option v-if="projectsLoading" disabled>
          Loading projects...
        </option>

        <option v-else-if="projectsError" disabled>
          {{ projectsError }}
        </option>

        <option v-else v-for="proj in normalizedProjects" :key="proj.value" :value="proj.value">
          {{ proj.label }}
        </option>
      </select>

      <button @click="nextStep" data-testid="project-continue" :disabled="!currentProject || projectContinueLoading"
        class="w-full bg-[#42389E] hover:opacity-90 text-white py-2 rounded-md disabled:opacity-50">
        {{ projectContinueLoading ? 'Loading...' : 'Continue' }}
      </button>
    </div>

    <!-- ================= STEP 1 ================= -->
    <div v-else-if="stepIndex === 1 && !activeProvider" class="max-w-7xl mx-auto">

      <div class="flex justify-center gap-12 mt-20 flex-wrap">

        <div v-for="(data, key) in visibleCloudStatus" :key="key" :data-testid="`provider-card-${key.toLowerCase()}`"
          class="w-[320px] bg-white border border-[rgba(66,56,158,0.5)] rounded-xl shadow-[0px_0px_30px_rgba(0,0,0,0.06)] p-6 flex flex-col items-center justify-between transition hover:shadow-md">

          <!-- Icon -->
          <img :src="providerIcons[key]" class="w-12 h-12 mb-4" />

          <!-- Provider Name -->
          <h3 class="text-lg font-semibold text-gray-800 mb-3">
            {{ key }}
          </h3>

          <!-- Status Badge -->
          <div class="px-4 py-[2px] rounded-full text-xs mb-4" :class="isPlanProviderComingSoon(key)
            ? 'bg-amber-100 text-amber-700 border border-amber-300'
            : data.connected
              ? 'bg-emerald-100 text-emerald-700 border border-emerald-300'
              : 'bg-gray-200 text-gray-600 border border-gray-300'">
            {{ isPlanProviderComingSoon(key) ? 'Not included in this plan' : (data.connected ? 'Connected' : 'Not Connected') }}
          </div>

          <p v-if="isPlanProviderComingSoon(key)" class="mb-4 text-center text-xs text-gray-500">
            This provider is not available for the current plan.
          </p>

          <!-- Details if connected -->
          <div v-if="data.connected && data.details" class="text-xs text-gray-600 mb-4 space-y-1 text-center">
            <div v-for="(value, detailKey) in data.details" :key="detailKey">
              <strong>{{ formatDetailLabel(detailKey) }}:</strong> {{ value }}
            </div>
          </div>

          <!-- Buttons -->
          <div class="w-full space-y-2">

            <!-- CONNECT -->
            <button v-if="!data.connected"
              :data-testid="`provider-connect-${key.toLowerCase()}`"
              @click="key === 'Azure' ? handleAzureConnectClick() : handleCloudConnect(key)"
              :disabled="isPlanProviderComingSoon(key)"
              class="w-full h-9 rounded-md border border-[#42389E] text-[#42389E] font-medium hover:bg-gray-50">
              {{ isPlanProviderComingSoon(key) ? 'Not included in this plan' : 'Connect' }}
            </button>

            <!-- AZURE DEPLOY -->
            <button v-if="key === 'Azure' && data.connected && !azureResourcesDeployed" @click="goToAzureResourcesStep"
              class="w-full h-9 rounded-md bg-[#42389E] text-white font-medium hover:opacity-90">
              Deploy Resources
            </button>

            <!-- CONFIGURE STORAGE -->
            <button
              v-if="supportsStorageConfig(key) && !isPlanProviderComingSoon(key) && data.connected && (key !== 'Azure' || azureResourcesDeployed) && !isStorageConfigured(key) && !isCheckingStorageConfig(key)"
              @click="openBucketConfig(key)"
              :data-testid="`provider-configure-storage-${key.toLowerCase()}`"
              class="w-full h-9 rounded-md bg-[#42389E] text-white font-medium hover:opacity-90">
              Configure Storage
            </button>

            <!-- STORAGE CONFIGURED + RECONFIGURE -->
            <div
              v-if="supportsStorageConfig(key) && !isPlanProviderComingSoon(key) && data.connected && (key !== 'Azure' || azureResourcesDeployed) && isStorageConfigured(key)"
              class="w-full space-y-2">

              <!-- Status badge -->
              <div
                class="w-full h-9 flex items-center justify-center rounded-md bg-[#42389E] text-white text-sm font-medium">
                Storage Configured
              </div>

              <button @click="openBucketConfig(key)"
                :data-testid="`provider-reconfigure-storage-${key.toLowerCase()}`"
                class="w-full h-9 rounded-md border border-[#42389E] text-[#42389E] font-medium hover:bg-gray-50">
                Reconfigure Storage
              </button>

            </div>

            <div v-if="supportsStorageConfig(key) && getConfiguredBucketName(key)"
              class="text-center text-xs text-gray-500">
              {{ key === 'Azure' ? 'Container' : 'Bucket' }}: {{ getConfiguredBucketName(key) }}
            </div>

            <!-- DISCONNECT -->
            <button v-if="data.connected" @click="openDisconnectModal(key)"
              class="w-full h-9 rounded-md bg-rose-500 text-white hover:bg-rose-600">
              Disconnect
            </button>

          </div>

        </div>

      </div>

      <!-- 📘 Help Link -->
      <div class="fixed bottom-6 right-6 z-50">
        <a href="https://docs.dartcloudfunctions.com/dartcloudfunctions/v0.0.1/cloud-integrations.html" target="_blank"
          class="bg-white border border-gray-200 shadow-md px-4 py-2 rounded-full text-sm text-gray-600 hover:text-[#42389E] hover:border-[#42389E] transition flex items-center gap-2">
          <span>📘</span>
          <span class="font-medium">
            View docs
          </span>
        </a>
      </div>

    </div>

    <!-- ================= AWS OIDC SETUP ================= -->
    <div v-else-if="stepIndex === 2 && activeProvider === 'AWS'" class="max-w-4xl mx-auto">
      <AwsOidcSetup :project-id="projectId" title="AWS OIDC Integration" provider-label="AWS"
        @verified="handleAwsOidcVerified" @cancel="closeAwsOidcFlow" />
    </div>



    <!-- ================= GCP SETUP (STEP 2) ================= -->
    <div v-else-if="stepIndex === 2 && activeProvider === 'GCP'"
      class="max-w-xl mx-auto bg-white border rounded-lg p-6">

      <h2 class="text-xl font-semibold mb-3">
        Step 1: Setup in GCP
      </h2>

      <p class="text-sm text-gray-600 mb-4">
        Run this once in your GCP project before continuing.
      </p>

      <!-- Issuer + Subject -->
      <div class="mb-4 text-xs space-y-2">
        <div class="bg-gray-100 p-2 rounded">
          <strong>Issuer:</strong> {{ gcpSetupState.issuer }}
        </div>
        <div class="bg-gray-100 p-2 rounded">
          <strong>Subject:</strong> {{ gcpSetupState.subject }}
        </div>
      </div>

      <!-- Toggle Commands -->
      <button @click="showCommands = !showCommands" class="text-sm text-[#42389E] mb-3">
        {{ showCommands ? 'Hide Commands' : 'Show Setup Commands' }}
      </button>

      <pre v-if="showCommands" class="bg-black text-green-400 p-3 rounded text-xs overflow-x-auto">
{{ gcpSetupState.setupCommand }}
  </pre>

      <!-- CTA -->
      <div class="mt-6 flex justify-between">
        <button @click="backStep" class="px-4 py-2 border rounded">
          Back
        </button>

        <button @click="stepIndex = 3" class="px-6 py-2 bg-[#42389E] text-white rounded">
          Continue
        </button>
      </div>
    </div>

    <!-- ================= GCP VERIFY (STEP 3) ================= -->
    <div v-else-if="stepIndex === 3 && activeProvider === 'GCP'"
      class="max-w-xl mx-auto bg-white border rounded-lg p-6">

      <h2 class="text-xl font-semibold mb-3">
        Step 2: Enter Details & Verify
      </h2>

      <p class="text-sm text-gray-500 mb-4">
        After completing GCP setup, enter the same values here.
      </p>

      <!-- Inputs -->
      <div class="space-y-3">
        <input v-model="gcpProjectId" placeholder="GCP Project ID" class="w-full border px-3 py-2 rounded-md" />
        <input v-model="gcpServiceAccount" placeholder="Service Account Email"
          class="w-full border px-3 py-2 rounded-md" />
        <input v-model="gcpProjectNumber" placeholder="Project Number" class="w-full border px-3 py-2 rounded-md" />
        <input v-model="gcpPool" placeholder="Workload Identity Pool" class="w-full border px-3 py-2 rounded-md" />
        <input v-model="gcpProvider" placeholder="Workload Identity Provider"
          class="w-full border px-3 py-2 rounded-md" />
      </div>

      <!-- Buttons -->
      <div class="flex justify-between mt-6">

        <button @click="stepIndex = 2" class="px-4 py-2 border rounded">
          Back
        </button>

        <button v-if="!gcpPendingVerification" @click="connectGCP" class="px-6 py-2 bg-[#42389E] text-white rounded">
          Save
        </button>

        <button v-else @click="verifyGCP" class="px-6 py-2 bg-green-600 text-white rounded">
          Verify
        </button>

      </div>

      <p v-if="gcpError" class="text-red-500 mt-3">
        {{ gcpError }}
      </p>

    </div>

    <!-- ================= AZURE SETUP ================= -->
    <div v-else-if="stepIndex === 2 && activeProvider === 'Azure'"
      class="max-w-xl mx-auto bg-white border border-gray-200 rounded-lg p-6">
      <h2 class="text-xl font-semibold text-gray-800 mb-3">
        Azure Setup
      </h2>

      <p class="text-sm text-gray-600 mb-3">
        DCF will create an enterprise application and assign Contributor
        access scoped to a dedicated resource group.
      </p>

      <p class="text-sm text-gray-600 mb-4">
        Required roles: Azure Subscription Owner (or RBAC admin) and
        Entra Application Administrator.
      </p>

      <p class="text-sm text-gray-500 mb-4">
        You'll be prompted for the DCF Project ID during deployment.
        Use the Project ID provided below.
      </p>

      <!-- Project ID -->
      <div class="bg-gray-100 border rounded-md p-3 mb-5 text-sm">
        <div class="font-medium text-gray-700 mb-1">DCF Project ID</div>
        <div class="font-mono text-xs break-all text-gray-600">
          {{ projectId }}
        </div>
      </div>

      <!-- Why Needed -->
      <div class="bg-gray-50 border rounded-md p-4 mb-5 text-sm">
        <div class="font-medium text-gray-700 mb-2">
          Why we need these details:
        </div>
        <ul class="list-disc pl-5 text-gray-600 space-y-1">
          <li>
            <strong>Tenant ID</strong> – Identifies your Microsoft Entra ID directory.
            Required so DCF authenticates in the correct Azure tenant.
          </li>
          <li>
            <strong>Subscription ID</strong> – Identifies which Azure subscription
            DCF will deploy and manage resources in.
          </li>
          <li>
            <strong>Application (Client) ID</strong> – Identifies the Azure App Registration
            created in the customer tenant. DCF uses this value for WIF token exchange.
          </li>
        </ul>
      </div>

      <!-- Inputs -->
      <div class="space-y-3 mb-4">
        <input v-model="azureForm.tenantId" placeholder="Tenant ID (GUID)"
          class="w-full border border-gray-300 rounded-md px-3 py-2 focus:ring-2 focus:ring-[#42389E]" />
        <input v-model="azureForm.clientId" placeholder="Application (Client) ID (GUID)"
          class="w-full border border-gray-300 rounded-md px-3 py-2 focus:ring-2 focus:ring-[#42389E]" />
        <input v-model="azureForm.subscriptionId" placeholder="Subscription ID (GUID)"
          class="w-full border border-gray-300 rounded-md px-3 py-2 focus:ring-2 focus:ring-[#42389E]" />
        <input v-model="azureForm.resourceGroupName" readonly
          class="w-full border border-gray-300 rounded-md px-3 py-2 bg-gray-100 text-gray-600 cursor-not-allowed" />

        <div class="bg-amber-50 border border-amber-200 rounded-md p-3 text-sm text-amber-700">
          <strong>Note:</strong> The resource group name is fixed to
          <code class="font-mono">dartcloudfunctions</code>.

          <br /><br />

          Make sure a resource group with this name exists in your Azure subscription.
          If it does not exist, please create a new resource group named
          <code class="font-mono">dartcloudfunctions</code> before proceeding.
        </div>
      </div>

      <!-- Buttons -->
      <div class="flex justify-between gap-3 mt-6">

        <button @click="backStep" class="px-6 py-2 border border-gray-300 rounded-md text-gray-700 hover:bg-gray-50">
          Back
        </button>

        <div class="flex gap-3">

          <button @click="launchAzureSetup" :disabled="!isAzureFormValid || azureLoading"
            class="px-6 py-2 bg-[#42389E] text-white rounded-md hover:opacity-90 disabled:opacity-50">
            {{ azureLoading ? 'Launching...' : (azurePendingVerification ? 'Relaunch Setup' : 'Launch Setup') }}
          </button>

          <button @click="goToAzureVerifyStep"
            class="px-6 py-2 border border-gray-300 rounded-md text-gray-700 hover:bg-gray-50">
            Continue
          </button>

        </div>

        <!-- Manual ARM Options -->

      </div>

      <p v-if="azureError" class="text-sm text-rose-600 mt-3">
        {{ azureError }}
      </p>
      <div v-if="azureCorrelationId" class="mt-4 space-y-2 text-sm">

        <button @click="showManualAzureModal = true" class="text-[#42389E] underline">
          Having issues with prefill? Use manual mode
        </button>

        <button @click="downloadInjectedArmTemplate" class="block text-[#42389E] underline">
          Or download ARM template and upload manually
        </button>

        <p class="text-xs text-gray-500">
          Use this option if your security policy blocks Azure Portal deep links.
        </p>

      </div>
    </div>

    <!-- ================= VERIFY ================= -->
    <div v-else-if="stepIndex === 3 && activeProvider === 'Azure'"
      class="max-w-md mx-auto bg-white border border-gray-200 rounded-lg p-6">
      <h2 class="text-lg font-semibold text-gray-800 mb-3">
        Verify Azure Connection
      </h2>

      <p class="text-sm text-gray-500 mb-4">
        Complete the deployment in the Azure Portal that opened in the previous step.
        Once finished, return here and click <strong>Verify Connection</strong>.
      </p>

      <p v-if="azurePendingVerification" class="text-xs text-gray-500 mb-4">
        Setup can be resumed after refresh. We'll reuse the Azure values already saved for this project.
      </p>

      <div class="flex justify-between mt-6">

        <button @click="backStep" class="px-6 py-2 border border-gray-300 rounded-md text-gray-700 hover:bg-gray-50">
          Back
        </button>

        <button @click="verifyAzureConnection" :disabled="azureLoading"
          class="px-6 py-2 bg-[#42389E] text-white rounded-md hover:opacity-90">
          {{ azureLoading ? 'Verifying...' : 'Verify Connection' }}
        </button>

      </div>

      <p v-if="azureError" class="text-sm text-rose-600 mt-3">
        {{ azureError }}
      </p>

      <!-- <div class="mt-5 text-xs text-gray-500">
        To disconnect: remove the Contributor role assignment
        on the resource group and delete the enterprise application
        in Entra ID.
      </div> -->
    </div>

    <!-- ================= AZURE RESOURCES DEPLOY ================= -->
    <div v-else-if="stepIndex === 4 && activeProvider === 'Azure'"
      class="max-w-xl mx-auto bg-white border border-gray-200 rounded-lg p-6">
      <h2 class="text-xl font-semibold text-gray-800 mb-3">
        Deploy Azure Resources
      </h2>
      <div v-if="!azureResourcesDeployed">
        <!-- Progress Bar -->
        <div class="mb-5">
          <div class="flex justify-between text-xs text-gray-500 mb-1">
            <span>Integration Progress</span>
            <span>{{ azureProgress }}%</span>
          </div>

          <div class="w-full bg-gray-200 rounded-full h-2 overflow-hidden">
            <div class="bg-[#42389E] h-2 transition-all duration-500" :style="{ width: azureProgress + '%' }"></div>
          </div>

          <div class="flex justify-between text-xs text-gray-500 mt-1">
            <span>IAM Setup</span>
            <span>Resources</span>
          </div>
        </div>

        <p class="text-sm text-gray-600 mb-4">
          Now that DCF has IAM permissions in your Azure account,
          we need to create the infrastructure required to run your functions.
        </p>

        <div class="mb-5">

          <label class="block text-sm font-medium text-gray-700 mb-2">
            Azure Region
          </label>

          <input v-model="azureDeploymentRegion" placeholder="Enter Azure region (e.g. eastus)"
            class="w-full border border-gray-300 rounded-md px-3 py-2 focus:ring-2 focus:ring-[#42389E]" />

          <p class="text-xs text-gray-500 mt-2">
            Enter the Azure region where you have sufficient App Service Plan quota.
            Example: eastus, westeurope, centralus.

            <a href="https://azure.microsoft.com/en-us/explore/global-infrastructure/geographies/" target="_blank"
              class="text-[#42389E] underline">
              View Azure regions
            </a>
          </p>
        </div>

        <div class="bg-gray-50 border rounded-md p-4 mb-5 text-sm">
          <ul class="list-disc pl-5 text-gray-600 space-y-1">
            <li>Azure Container Registry (stores docker images)</li>
            <li>App Service Plan (compute environment)</li>
            <li>App Service (runs your deployed functions)</li>
          </ul>
        </div>

        <!-- Resource Status -->
        <div v-if="azureResourcesDeployed" class="bg-gray-50 border rounded-md p-4 mb-4">
          <div class="text-sm font-medium text-gray-700 mb-2">
            Resource Status
          </div>

          <div class="space-y-2 text-sm">

            <div class="flex justify-between">
              <span>Azure Container Registry</span>
              <span class="text-emerald-600">✔ Ready</span>
            </div>

            <div class="flex justify-between">
              <span>App Service Plan</span>
              <span class="text-emerald-600">✔ Ready</span>
            </div>

            <div class="flex justify-between">
              <span>App Service</span>
              <span class="text-emerald-600">✔ Ready</span>
            </div>

          </div>
        </div>

        <div class="mt-6 space-y-3">

          <!-- Primary action -->
          <button @click="deployAzureResourcesAutomatically"
            :disabled="!azureDeploymentRegion || azureResourcesDeployed"
            class="w-full px-6 py-2 bg-[#42389E] text-white rounded-md hover:opacity-90 disabled:opacity-50">
            Deploy Automatically
          </button>

          <!-- Secondary actions -->
          <div class="flex gap-3">

            <button @click="downloadAzureResourcesTemplate" :disabled="!azureDeploymentRegion || azureResourcesDeployed"
              class="px-6 py-2 border border-gray-300 rounded-md text-gray-700 hover:bg-gray-50 disabled:opacity-50 disabled:cursor-not-allowed">
              Download ARM Template
            </button>

            <button @click="verifyAzureResources" :disabled="verifyingResources || azureResourcesDeployed"
              class="flex-1 px-4 py-2 border border-[#42389E] text-[#42389E] rounded-md hover:bg-[#42389E] hover:text-white">
              {{ verifyingResources ? 'Verifying...' : 'Verify Resources' }}
            </button>

          </div>

          <!-- Back -->
          <button @click="backStep"
            class="w-full border border-gray-300 rounded-md py-2 text-gray-700 hover:bg-gray-50">
            Back
          </button>

        </div>

        <p v-if="azureResourcesError" class="text-sm text-rose-600 mt-3">
          {{ azureResourcesError }}
        </p>

        <div v-if="azureResourcesDeployed"
          class="bg-emerald-50 border border-emerald-200 text-emerald-700 text-sm rounded-md p-4 mt-4">
          Azure infrastructure successfully deployed and verified.
        </div>
      </div>

      <div v-else class="space-y-4">
        <div class="bg-emerald-50 border border-emerald-200 text-emerald-700 text-sm rounded-md p-4">
          Azure infrastructure has already been deployed and verified.
        </div>

        <div class="bg-gray-50 border rounded-md p-4 text-sm text-gray-600">
          <div v-if="isStorageConfigured('Azure')">
            Storage is already configured for this project.
          </div>
          <div v-else>
            The next step is to configure the Azure storage container for this project.
          </div>
        </div>

        <button v-if="!isStorageConfigured('Azure')" @click="openBucketConfig('Azure')"
          class="w-full px-6 py-2 bg-[#42389E] text-white rounded-md hover:opacity-90">
          Configure Storage
        </button>

        <button @click="goToIntegrationsDashboard"
          class="w-full border border-gray-300 rounded-md py-2 text-gray-700 hover:bg-gray-50">
          Back to Integrations
        </button>
      </div>
    </div>


    <!-- ================= AZURE BUCKET CONFIG ================= -->
    <div v-else-if="stepIndex === 5 && activeProvider" class="max-w-xl mx-auto bg-white border rounded-lg p-6">
      <h2 class="text-xl font-semibold mb-3">
        Configure Storage
      </h2>

      <p class="text-sm text-gray-600 mb-4">
        Enter your {{ activeProvider }} storage {{ activeProvider === 'Azure' ? 'container' : 'bucket' }} name.
      </p>

      <p v-if="activeProvider === 'Azure'" class="text-xs text-gray-500 mb-4">
        This step saves the container name for the project. It does not perform a full Azure container existence
        check on its own.
      </p>

      <input v-model="bucketName" data-testid="storage-bucket-name"
        :placeholder="activeProvider === 'Azure' ? 'Enter container name' : 'Enter bucket name'"
        class="w-full border px-3 py-2 rounded-md mb-3" />

      <div v-if="activeProvider === 'AWS'" class="mb-3">
        <label class="block text-sm text-gray-700 mb-1">CodeBuild Project</label>
        <input v-model="awsCodebuildProject" data-testid="aws-codebuild-project" placeholder="dcf-lambda-build"
          class="w-full border px-3 py-2 rounded-md" />
      </div>

      <div v-if="activeProvider === 'AWS'" class="mb-3">
        <label class="block text-sm text-gray-700 mb-1">ECR Repository URI</label>
        <input v-model="awsEcrRepositoryUri" data-testid="aws-ecr-repository-uri"
          placeholder="123456789012.dkr.ecr.us-east-1.amazonaws.com/dcf-lambda-repo"
          class="w-full border px-3 py-2 rounded-md" />
      </div>

      <div v-if="activeProvider === 'AWS'" class="mb-3">
        <label class="block text-sm text-gray-700 mb-1">Lambda Execution Role ARN</label>
        <input v-model="awsLambdaExecutionRoleArn" data-testid="aws-lambda-execution-role-arn"
          placeholder="arn:aws:iam::123456789012:role/lambda-execution-role"
          class="w-full border px-3 py-2 rounded-md" />
      </div>

      <!-- VALIDATE -->
      <button @click="handleValidateBucket" data-testid="storage-validate"
        :disabled="!bucketName || isChecking || (activeProvider === 'AWS' && isAwsStorageRuntimeInputMissing)"
        class="w-full bg-[#42389E] text-white py-2 rounded-md mb-3">
        {{ isChecking ? 'Validating...' : 'Validate' }}
      </button>

      <p v-if="bucketError" class="text-sm text-rose-600">
        {{ bucketError }}
      </p>

      <p v-if="isValid" class="text-sm text-emerald-600">
        {{ activeProvider === 'Azure'
          ? 'Azure access check passed. You can save this container name.'
          : 'Storage is accessible' }}
      </p>

      <!-- SAVE -->
      <button v-if="isValid" @click="handleSaveBucket"
        data-testid="storage-save"
        :disabled="bucketSaving || (activeProvider === 'AWS' && isAwsStorageRuntimeInputMissing)"
        class="w-full bg-green-600 text-white py-2 rounded-md mt-3">
        {{ bucketSaving ? 'Saving...' : 'Save Configuration' }}
      </button>
    </div>

    <!-- ================= GCP BUCKET CONFIG ================= -->
    <div v-else-if="stepIndex === 7 && activeProvider === 'GCP'"
      class="max-w-xl mx-auto bg-white border rounded-lg p-6">
      <h2 class="text-xl font-semibold mb-3">
        GCP Configuration
      </h2>

      <p class="text-sm text-gray-600 mb-4">
        Enter your Google Cloud Storage bucket name.
      </p>

      <input v-model="gcpBucketName" placeholder="Enter GCS bucket name"
        class="w-full border px-3 py-2 rounded-md mb-3" />

      <label class="block text-sm text-gray-700 mb-1">GCP Region</label>
      <input v-model="gcpDeploymentRegion" placeholder="us-central1" class="w-full border px-3 py-2 rounded-md mb-3" />

      <label class="block text-sm text-gray-700 mb-1">Artifact Registry Repository</label>
      <input v-model="gcpArtifactRepository" placeholder="dcf-repo" class="w-full border px-3 py-2 rounded-md mb-3" />

      <label class="block text-sm text-gray-700 mb-1">Runtime Target</label>
      <select v-model="gcpRuntimeTarget" class="w-full border px-3 py-2 rounded-md mb-3">
        <option value="" disabled>Select runtime target</option>
        <option value="cloud_run">Cloud Run</option>
        <option v-if="allowGkeRuntimeTarget" value="gke">GKE</option>
      </select>

      <label v-if="gcpRuntimeTarget === 'cloud_run'" class="block text-sm text-gray-700 mb-1">
        Cloud Run Service Name
      </label>
      <input v-if="gcpRuntimeTarget === 'cloud_run'" v-model="gcpServiceName" placeholder="dartcloudfunctions-test"
        class="w-full border px-3 py-2 rounded-md mb-3" />

      <label v-if="gcpRuntimeTarget === 'gke'" class="block text-sm text-gray-700 mb-1">Kubernetes Namespace</label>
      <input v-if="gcpRuntimeTarget === 'gke'" v-model="gcpNamespace" placeholder="default"
        class="w-full border px-3 py-2 rounded-md mb-3" />

      <!-- VALIDATE -->
      <button @click="handleGcpValidate" :disabled="!gcpBucketName || gcpBucketLoading"
        class="w-full bg-[#42389E] text-white py-2 rounded-md mb-3">
        {{ gcpBucketLoading ? 'Validating...' : 'Validate' }}
      </button>
      <p v-if="gcpHasValidated && !gcpBucketError" class="text-sm text-emerald-600">
        config accessible.
      </p>



      <p v-if="gcpBucketError" class="text-sm text-rose-600">
        {{ gcpBucketError }}
      </p>

      <!-- SAVE -->
      <button v-if="gcpHasValidated && !gcpBucketError" @click="saveGcpBucket"
        :disabled="gcpBucketLoading || !gcpDeploymentRegion.trim() || !gcpArtifactRepository.trim() || !gcpRuntimeTarget"
        class="w-full bg-green-600 text-white py-2 rounded-md mt-3">
        {{ gcpBucketLoading ? 'Saving...' : 'Save Configuration' }}
      </button>
    </div>

    <!-- ================= AZURE READY ================= -->
    <div v-else-if="stepIndex === 6 && activeProvider === 'Azure' && azureResourcesDeployed"
      class="max-w-xl mx-auto bg-white border border-gray-200 rounded-lg p-6">

      <h2 class="text-xl font-semibold text-gray-800 mb-4">
        Azure Infrastructure Ready
      </h2>

      <div class="bg-emerald-50 border border-emerald-200 rounded-md p-4 text-sm text-emerald-700">
        Azure infrastructure has already been deployed and verified.
      </div>

      <div class="mt-4 text-sm text-gray-600">
        Your project is ready to deploy functions to Azure.
      </div>

    </div>

    <!-- ================= MANUAL MODAL ================= -->
    <div v-if="showManualAzureModal" class="fixed inset-0 bg-black/30 flex items-center justify-center z-50">
      <div class="bg-white w-full max-w-md rounded-lg p-6 border">
        <h3 class="text-lg font-semibold text-gray-800 mb-4">
          Manual Deployment Values
        </h3>

        <p class="text-sm text-gray-500 mb-4">
          If Azure Portal did not auto-fill the parameters,
          copy the values below and paste them into the deployment wizard.
        </p>

        <div class="space-y-3 text-sm">
          <div>
            <div class="text-gray-600 mb-1">Azure Application (Client) ID</div>
            <div class="flex gap-2">
              <input :value="azureClientId" readonly class="flex-1 border rounded-md px-2 py-1 text-xs bg-gray-50" />
              <button @click="copyToClipboard(azureClientId)"
                class="bg-[#42389E] text-white px-3 rounded-md text-xs">Copy</button>
            </div>
          </div>

          <div>
            <div class="text-gray-600 mb-1">Correlation ID</div>
            <div class="flex gap-2">
              <input :value="azureCorrelationId" readonly
                class="flex-1 border rounded-md px-2 py-1 text-xs bg-gray-50" />
              <button @click="copyToClipboard(azureCorrelationId)"
                class="bg-[#42389E] text-white px-3 rounded-md text-xs">Copy</button>
            </div>
          </div>
        </div>

        <div class="mt-5 text-right">
          <button @click="showManualAzureModal = false" class="text-sm text-gray-600 hover:text-gray-800">
            Close
          </button>
        </div>
      </div>
    </div>

    <!-- Disconnect Confirmation Modal -->
    <div v-if="showDisconnectModal" class="fixed inset-0 bg-black/40 flex items-center justify-center z-50">
      <div class="bg-white w-full max-w-sm rounded-lg p-6 border">

        <h3 class="text-lg font-semibold text-gray-800 mb-3">
          Disconnect {{ providerToDisconnect }}?
        </h3>

        <p class="text-sm text-gray-600 mb-5">
          This will disconnect the {{ providerToDisconnect }} integration
          from this project. Existing deployed functions will not be affected.
        </p>

        <div class="flex justify-end gap-3">
          <button @click="showDisconnectModal = false"
            class="px-4 py-2 text-sm border rounded-md text-gray-600 hover:bg-gray-50" :disabled="disconnectLoading">
            Cancel
          </button>

          <button @click="confirmDisconnect" :disabled="disconnectLoading"
            class="px-4 py-2 text-sm bg-rose-500 hover:bg-rose-600 text-white rounded-md disabled:opacity-50">
            {{ disconnectLoading ? 'Disconnecting...' : 'Disconnect' }}
          </button>
        </div>

      </div>
    </div>
  </div>

  <div v-if="showAzureIntroModal" class="fixed inset-0 bg-black/40 flex items-center justify-center z-50">
    <div class="bg-white w-full max-w-lg rounded-lg p-6 border">

      <h3 class="text-lg font-semibold mb-3">
        Connect Azure
      </h3>

      <p class="text-sm text-gray-600 mb-4">
        Dart Cloud Functions will configure Azure access so your
        project can deploy and run serverless functions.
      </p>

      <div class="bg-gray-50 border rounded-md p-4 text-sm mb-4">
        <div class="font-medium mb-2">What will happen:</div>
        <ul class="list-disc pl-5 space-y-1 text-gray-600">
          <li>Create an Azure Enterprise Application</li>
          <li>Configure Workload Identity Federation</li>
          <li>Assign Contributor access to a resource group</li>
          <li>Deploy serverless infrastructure</li>
        </ul>
      </div>

      <div class="bg-gray-50 border rounded-md p-4 text-sm mb-4">
        <div class="font-medium mb-2">You will need:</div>
        <ul class="list-disc pl-5 space-y-1 text-gray-600">
          <li>Tenant ID</li>
          <li>Application (Client) ID</li>
          <li>Subscription ID</li>
          <li>Subscription Owner or RBAC Admin role</li>
        </ul>
      </div>

      <div class="bg-amber-50 border border-amber-200 rounded-md p-4 text-sm text-amber-700 mb-4">
        <strong>Important:</strong> Make sure your Azure subscription has sufficient
        quota in the region where the resources will be created.

        <br /><br />

        The deployment creates infrastructure such as an
        <strong>App Service Plan</strong>. If the region does not have available
        quota for App Service resources, the deployment may fail.

        <br /><br />

        You may need to verify your subscription quotas or choose a region
        where App Service resources are available.
      </div>

      <div class="flex justify-end gap-3">
        <button @click="showAzureIntroModal = false" class="px-4 py-2 border rounded-md text-gray-600">
          Cancel
        </button>

        <button @click="proceedAzureConnect" class="px-4 py-2 bg-[#42389E] text-white rounded-md">
          Continue
        </button>
      </div>

    </div>
  </div>
</template>
