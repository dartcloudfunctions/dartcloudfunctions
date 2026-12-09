import { computed, ref, unref } from 'vue'
import { useApiBaseUrl } from '~/composables/useApiBaseUrl'
import { getTenantRequestHeaders } from '~/composables/useTenantOrganization'

type MaybeRef<T> = T | { value: T }

type AwsOidcOptions = {
  projectId: MaybeRef<string | null | undefined>
}

const parseJsonSafely = async (response: Response) => {
  try {
    return await response.json()
  } catch {
    return {}
  }
}

const getIdToken = () => {
  const token = globalThis.localStorage?.getItem('idToken')
  if (!token) return null
  return token.startsWith('Bearer ') ? token.slice('Bearer '.length).trim() : token
}

export const useAwsOidcIntegration = (options: AwsOidcOptions) => {
  const apiBaseUrl = useApiBaseUrl()
  const setupCommands = ref<Record<string, any> | null>(null)
  const roleArn = ref('')
  const region = ref('')
  const setupLoading = ref(false)
  const verifyLoading = ref(false)
  const errorMessage = ref('')
  const successMessage = ref('')
  const copyMessage = ref('')
  const lastVerifyResult = ref<Record<string, any> | null>(null)

  const resolvedProjectId = computed(() =>
    `${unref(options.projectId as any) ?? ''}`.trim(),
  )

  const hasSetupCommands = computed(() => {
    return Array.isArray(setupCommands.value?.steps) && setupCommands.value.steps.length > 0
  })

  const canVerify = computed(() => {
    return (
      !!resolvedProjectId.value &&
      !!roleArn.value.trim() &&
      !!region.value.trim() &&
      !verifyLoading.value
    )
  })

  const clearMessages = () => {
    errorMessage.value = ''
    successMessage.value = ''
    copyMessage.value = ''
  }

  const copyValue = async (value: string) => {
    copyMessage.value = ''

    try {
      await navigator.clipboard.writeText(value)
      copyMessage.value = 'Copied to clipboard.'
      return true
    } catch {
      errorMessage.value = 'Failed to copy to clipboard.'
      return false
    }
  }

  const fetchSetupCommands = async () => {
    clearMessages()

    if (!resolvedProjectId.value) {
      errorMessage.value = 'Project is not selected.'
      return null
    }

    const idToken = getIdToken()
    if (!idToken) {
      errorMessage.value = 'Authorization missing. Please log in again.'
      return null
    }

    setupLoading.value = true

    try {
      const response = await fetch(
        `${apiBaseUrl}/api/v1/projects/${resolvedProjectId.value}/integrations/aws/oidc/setup-commands`,
        {
          method: 'GET',
          headers: getTenantRequestHeaders(idToken),
        },
      )

      const data = await parseJsonSafely(response)

      if (!response.ok || data.success === false) {
        throw new Error(data.message || 'Failed to fetch AWS setup commands')
      }

      setupCommands.value = data.setupCommands || data
      return setupCommands.value
    } catch (error: any) {
      errorMessage.value = error.message || 'Failed to fetch AWS setup commands'
      return null
    } finally {
      setupLoading.value = false
    }
  }

  const verifyConnection = async () => {
    clearMessages()

    if (!resolvedProjectId.value) {
      errorMessage.value = 'Project is not selected.'
      return null
    }

    const idToken = getIdToken()
    if (!idToken) {
      errorMessage.value = 'Authorization missing. Please log in again.'
      return null
    }

    if (!roleArn.value.trim() || !region.value.trim()) {
      errorMessage.value = 'Role ARN and region are required.'
      return null
    }

    verifyLoading.value = true

    try {
      const response = await fetch(
        `${apiBaseUrl}/api/v1/projects/${resolvedProjectId.value}/integrations/aws/oidc/verify`,
        {
          method: 'POST',
          headers: getTenantRequestHeaders(idToken),
          body: JSON.stringify({
            roleArn: roleArn.value.trim(),
            region: region.value.trim(),
          }),
        },
      )

      const data = await parseJsonSafely(response)

      if (!response.ok || data.success === false) {
        throw new Error(data.message || 'Failed to verify AWS OIDC trust')
      }

      lastVerifyResult.value = data
      successMessage.value = data.message || 'AWS connected successfully.'
      return data
    } catch (error: any) {
      errorMessage.value = error.message || 'Failed to verify AWS OIDC trust'
      return null
    } finally {
      verifyLoading.value = false
    }
  }

  return {
    canVerify,
    copyMessage,
    copyValue,
    errorMessage,
    fetchSetupCommands,
    hasSetupCommands,
    lastVerifyResult,
    region,
    resolvedProjectId,
    roleArn,
    setupCommands,
    setupLoading,
    successMessage,
    verifyConnection,
    verifyLoading,
  }
}
