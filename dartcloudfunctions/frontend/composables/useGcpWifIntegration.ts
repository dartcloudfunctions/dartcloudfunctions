import { computed, ref, unref, watch } from 'vue'
import { useApiBaseUrl } from '~/composables/useApiBaseUrl'

type MaybeRef<T> = T | { value: T }

type GcpWifOptions = {
  projectId: MaybeRef<string>
  initialGcpProjectId?: MaybeRef<string>
  initialServiceAccountEmail?: MaybeRef<string>
}

export type GcpWifBindingContext = {
  runtimeProjectId: string
  runtimeServiceAccountEmail: string
  environmentName: string
}

export type GcpVerifyGuidance = {
  code?: string
  title: string
  message: string
  command?: string
  missingPermission?: string
}

const parseJson = async (response: Response): Promise<Record<string, any>> => {
  try {
    const body = await response.json()
    return body && typeof body === 'object' ? body : {}
  } catch (_) {
    return {}
  }
}

const getAuthHeader = () => {
  const token = globalThis.localStorage?.getItem('idToken')
  if (!token) return null
  return token.startsWith('Bearer ') ? token : `Bearer ${token}`
}

// Keep this aligned with the live GKE subject values in the devops HelmRelease
// files. Frontend uses it only to render the command customers must run.
export const buildGcpWifBindingContext = (
  apiBaseUrl: string,
): GcpWifBindingContext => {
  const hostname = new URL(apiBaseUrl).hostname
  const runtimeProjectId = 'aortem-prod'
  const isDev = hostname.startsWith('dev-')

  return {
    runtimeProjectId,
    runtimeServiceAccountEmail: isDev
      ? 'flux-gsa-dcf-dev@aortem-prod.iam.gserviceaccount.com'
      : 'flux-gsa-dartcloudfunctions@aortem-prod.iam.gserviceaccount.com',
    environmentName: isDev ? 'development' : 'production',
  }
}

const buildSetupCommand = (
  serviceAccountEmail: string,
  bindingContext: GcpWifBindingContext,
) => {
  if (!serviceAccountEmail.trim()) return ''

  return [
    'gcloud iam service-accounts add-iam-policy-binding \\',
    `  ${serviceAccountEmail.trim()} \\`,
    `  --member="serviceAccount:${bindingContext.runtimeServiceAccountEmail}" \\`,
    '  --role="roles/iam.serviceAccountTokenCreator"',
  ].join('\n')
}

const normalizeVerifyGuidance = (
  data: Record<string, any>,
  fallbackCommand: string,
): GcpVerifyGuidance | null => {
  const guidance = data.guidance
  if (guidance && typeof guidance === 'object') {
    return {
      code: data.errorCode?.toString().trim() || undefined,
      title:
        guidance.title?.toString().trim() ||
        'GCP verification guidance',
      message:
        guidance.message?.toString().trim() ||
        data.error?.toString().trim() ||
        data.message?.toString().trim() ||
        'Review the GCP IAM configuration and retry verification.',
      command: guidance.command?.toString().trim() || undefined,
      missingPermission:
        guidance.missingPermission?.toString().trim() || undefined,
    }
  }

  const rawError = `${data.error || ''} ${data.message || ''}`
  if (!rawError.includes('iam.serviceAccounts.getAccessToken')) {
    return null
  }

  return {
    code: data.errorCode?.toString().trim() || 'TOKEN_CREATOR_MISSING',
    title: 'Service Account Impersonation Permission Missing',
    message:
      'DCF cannot impersonate your service account. You need to grant Service Account Token Creator permission.',
    command: fallbackCommand,
    missingPermission: 'iam.serviceAccounts.getAccessToken',
  }
}

export const useGcpWifIntegration = (options: GcpWifOptions) => {
  const apiBaseUrl = useApiBaseUrl()

  const gcpProjectId = ref('')
  const serviceAccountEmail = ref('')
  const connectLoading = ref(false)
  const verifyLoading = ref(false)
  const errorMessage = ref('')
  const successMessage = ref('')
  const copyMessage = ref('')
  const connectResult = ref<Record<string, any> | null>(null)
  const lastVerifyResult = ref<Record<string, any> | null>(null)
  const remediation = ref<GcpVerifyGuidance | null>(null)

  const resolvedProjectId = computed(() => `${unref(options.projectId) ?? ''}`.trim())
  const bindingContext = computed(() => buildGcpWifBindingContext(apiBaseUrl))

  watch(
    () => [
      `${unref(options.initialGcpProjectId ?? '') ?? ''}`.trim(),
      `${unref(options.initialServiceAccountEmail ?? '') ?? ''}`.trim(),
    ],
    ([initialProjectId, initialServiceAccount]) => {
      if (initialProjectId && !gcpProjectId.value) {
        gcpProjectId.value = initialProjectId
      }
      if (initialServiceAccount && !serviceAccountEmail.value) {
        serviceAccountEmail.value = initialServiceAccount
      }
    },
    { immediate: true },
  )

  const verifyEndpoint = computed(() => {
    const endpoint =
      connectResult.value?.nextStep?.verifyEndpoint?.toString().trim() || ''

    if (endpoint) return endpoint
    if (!resolvedProjectId.value) return ''

    return `/projects/${resolvedProjectId.value}/integrations/gcp/wif/verify`
  })

  const verifyPayload = computed(() => {
    const payload = connectResult.value?.nextStep?.verifyBody
    if (payload && typeof payload === 'object') {
      return payload
    }

    return {
      gcpProjectId: gcpProjectId.value.trim(),
      serviceAccountEmail: serviceAccountEmail.value.trim(),
    }
  })

  const setupCommand = computed(() => {
    const backendCommand =
      connectResult.value?.nextStep?.setupCommand?.toString().trim() || ''

    if (backendCommand) return backendCommand

    return buildSetupCommand(
      serviceAccountEmail.value,
      bindingContext.value,
    )
  })

  const canConnect = computed(() => {
    return (
      !!resolvedProjectId.value &&
      !!gcpProjectId.value.trim() &&
      !!serviceAccountEmail.value.trim() &&
      !connectLoading.value
    )
  })

  const canVerify = computed(() => {
    return (
      !!resolvedProjectId.value &&
      !!gcpProjectId.value.trim() &&
      !!serviceAccountEmail.value.trim() &&
      !!verifyEndpoint.value &&
      !verifyLoading.value
    )
  })

  const clearMessages = () => {
    errorMessage.value = ''
    successMessage.value = ''
    copyMessage.value = ''
    remediation.value = null
  }

  const copyValue = async (value: string) => {
    copyMessage.value = ''
    try {
      await navigator.clipboard.writeText(value)
      copyMessage.value = 'Copied to clipboard.'
      return true
    } catch (_) {
      errorMessage.value = 'Failed to copy to clipboard.'
      return false
    }
  }

  const connectSetup = async () => {
    clearMessages()

    if (!resolvedProjectId.value) {
      errorMessage.value = 'Project is not selected.'
      return null
    }

    const authHeader = getAuthHeader()
    if (!authHeader) {
      errorMessage.value = 'Authorization missing. Please log in again.'
      return null
    }

    if (!gcpProjectId.value.trim() || !serviceAccountEmail.value.trim()) {
      errorMessage.value = 'GCP project ID and service account email are required.'
      return null
    }

    connectLoading.value = true

    try {
      const response = await fetch(
        `${apiBaseUrl}/api/v1/projects/${resolvedProjectId.value}/integrations/gcp/wif/connect`,
        {
          method: 'POST',
          headers: {
            Authorization: authHeader,
            'Content-Type': 'application/json',
          },
          body: JSON.stringify({
            gcpProjectId: gcpProjectId.value.trim(),
            serviceAccountEmail: serviceAccountEmail.value.trim(),
          }),
        },
      )

      const data = await parseJson(response)

      if (!response.ok || data.success === false) {
        throw new Error(
          data.message ||
            data.error ||
            'Failed to save GCP Workload Identity setup.',
        )
      }

      connectResult.value = data
      successMessage.value =
        data.message || 'GCP Workload Identity setup saved successfully.'

      return data
    } catch (error: any) {
      errorMessage.value =
        error?.message || 'Failed to save GCP Workload Identity setup.'
      return null
    } finally {
      connectLoading.value = false
    }
  }

  const verifyConnection = async () => {
    clearMessages()

    if (!resolvedProjectId.value) {
      errorMessage.value = 'Project is not selected.'
      return null
    }

    const authHeader = getAuthHeader()
    if (!authHeader) {
      errorMessage.value = 'Authorization missing. Please log in again.'
      return null
    }

    if (!canVerify.value) {
      errorMessage.value = 'Complete the GCP setup details before verifying.'
      return null
    }

    verifyLoading.value = true

    try {
      const endpoint = verifyEndpoint.value.startsWith('http')
        ? verifyEndpoint.value
        : `${apiBaseUrl}/api/v1${verifyEndpoint.value}`

      const response = await fetch(endpoint, {
        method: 'POST',
        headers: {
          Authorization: authHeader,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify(verifyPayload.value),
      })

      const data = await parseJson(response)
      const fallbackCommand = buildSetupCommand(
        serviceAccountEmail.value,
        bindingContext.value,
      )

      if (!response.ok || data.success === false) {
        remediation.value = normalizeVerifyGuidance(data, fallbackCommand)
        throw new Error(
          data.message ||
            data.error ||
            'Failed to verify GCP Workload Identity connection.',
        )
      }

      lastVerifyResult.value = data
      successMessage.value = data.message || 'GCP connected successfully.'

      return data
    } catch (error: any) {
      errorMessage.value =
        error?.message || 'Failed to verify GCP Workload Identity connection.'
      return null
    } finally {
      verifyLoading.value = false
    }
  }

  return {
    bindingContext,
    canConnect,
    canVerify,
    connectLoading,
    connectResult,
    connectSetup,
    copyMessage,
    copyValue,
    errorMessage,
    gcpProjectId,
    lastVerifyResult,
    remediation,
    serviceAccountEmail,
    setupCommand,
    successMessage,
    verifyConnection,
    verifyEndpoint,
    verifyLoading,
  }
}
