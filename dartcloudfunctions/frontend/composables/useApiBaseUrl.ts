const normalizeUrl = (value?: string | null) => value?.trim().replace(/\/+$/, '') || ''

const readPublicRuntimeConfig = () => {
  try {
    return useRuntimeConfig().public
  } catch (_) {
    if (typeof window !== 'undefined') {
      return (window as typeof window & { __NUXT__?: { config?: { public?: Record<string, string> } } })
        .__NUXT__?.config?.public || {}
    }

    return {}
  }
}

const getConfiguredApiBaseUrl = () => {
  const apiBaseUrl = normalizeUrl(readPublicRuntimeConfig().apiBaseUrl)

  if (!apiBaseUrl) {
    throw new Error(
      'Missing public.apiBaseUrl runtime config. Set NUXT_PUBLIC_API_BASE_URL for this frontend build.',
    )
  }

  return apiBaseUrl
}

const getConfiguredDeploymentApiBaseUrl = () =>
  normalizeUrl(readPublicRuntimeConfig().deploymentApiBaseUrl) ||
  getConfiguredApiBaseUrl()

export const useApiBaseUrl = () => getConfiguredApiBaseUrl()

export const useApiV1BaseUrl = () => `${getConfiguredApiBaseUrl()}/api/v1`

export const useDeploymentApiBaseUrl = () => getConfiguredDeploymentApiBaseUrl()

export const useDeploymentApiV1BaseUrl = () =>
  `${getConfiguredDeploymentApiBaseUrl()}/api/v1`

export const useAuthApiBaseUrl = () => `${useApiV1BaseUrl()}/auth`

export const useSandboxApiBaseUrl = () => `${getConfiguredApiBaseUrl()}/api/internal/sandbox`
