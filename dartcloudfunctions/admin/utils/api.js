import { useRuntimeConfig } from '#imports'

const trimTrailingSlashes = (value = '') => value.replace(/\/+$/, '')
const ensureLeadingSlash = (value = '') => {
  if (!value) return ''
  return value.startsWith('/') ? value : `/${value}`
}
//
const resolveApiBaseFromHostname = () => {
  const hostname = globalThis.window?.location?.hostname || ''
  return hostname === 'manage-ops.dartcloudfunctions.com' ? PROD_API_BASE : DEV_API_BASE
}

export const getApiBase = () => {
  const configuredBase = trimTrailingSlashes(useRuntimeConfig().public.apiBaseUrl || '')
  return configuredBase || resolveApiBaseFromHostname()
}

export const getApiRoot = getApiBase

export const buildApiUrl = (path = '') => `${getApiBase()}${ensureLeadingSlash(path)}`

export const buildApiRootUrl = buildApiUrl

export const buildApiV1Url = (path = '') => buildApiUrl(`/api/v1${ensureLeadingSlash(path)}`)
