import { useRuntimeConfig } from '#imports'

const trimTrailingSlashes = (value = '') => value.replace(/\/+$/, '')
const ensureLeadingSlash = (value = '') => {
  if (!value) return ''
  return value.startsWith('/') ? value : `/${value}`
}

const resolveApiBaseFromHostname = () => {
  const hostname = globalThis.window?.location?.hostname || ''
  return hostname === 'app.dartcloudfunctions.com' ? PROD_API_BASE : DEV_API_BASE
}

export const getApiBase = () => {
  const configuredBase = trimTrailingSlashes(useRuntimeConfig().public.apiBaseUrl || '')
  return configuredBase || resolveApiBaseFromHostname()
}

export const getApiRoot = () => getApiBase().replace(/\/api\/v1$/, '')

export const buildApiUrl = (path = '') => `${getApiBase()}${ensureLeadingSlash(path)}`

export const buildApiV1Url = buildApiUrl

export const buildApiRootUrl = (path = '') => `${getApiRoot()}${ensureLeadingSlash(path)}`
