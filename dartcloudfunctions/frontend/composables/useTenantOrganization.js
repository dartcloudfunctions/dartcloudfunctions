import { useApiV1BaseUrl } from '~/composables/useApiBaseUrl'

const ORGANIZATION_STORAGE_KEYS = ['current_organization', 'organization_name']
const isClient = () => typeof window !== 'undefined'

export const getStoredOrganizationName = () => {
  if (!isClient()) {
    return ''
  }

  for (const key of ORGANIZATION_STORAGE_KEYS) {
    const value = globalThis.localStorage.getItem(key)?.trim()
    if (value) {
      return value
    }
  }

  return ''
}

export const persistOrganizationName = organizationName => {
  if (!isClient()) {
    return
  }

  const normalizedName = organizationName?.trim() || ''
  if (!normalizedName) {
    return
  }

  for (const key of ORGANIZATION_STORAGE_KEYS) {
    globalThis.localStorage.setItem(key, normalizedName)
  }
}

const readStoredBackendAuthContext = () => {
  if (!isClient()) {
    return null
  }

  try {
    const raw = globalThis.localStorage.getItem('backendAuthContext')
    return raw ? JSON.parse(raw) : null
  } catch {
    return null
  }
}

const organizationNameFromAuthContext = () => {
  const context = readStoredBackendAuthContext()
  const firstMembership = Array.isArray(context?.tenants)
    ? context.tenants[0]
    : null

  return (
    context?.active_tenant_name?.toString().trim() ||
    context?.activeTenantName?.toString().trim() ||
    context?.tenant?.name?.toString().trim() ||
    context?.organization?.name?.toString().trim() ||
    firstMembership?.tenant_name?.toString().trim() ||
    ''
  )
}

const tenantIdFromAuthContext = () => {
  const context = readStoredBackendAuthContext()
  const firstMembership = Array.isArray(context?.tenants)
    ? context.tenants[0]
    : null

  return (
    globalThis.localStorage.getItem('activeTenantId')?.trim() ||
    context?.active_tenant_id?.toString().trim() ||
    context?.activeTenantId?.toString().trim() ||
    context?.canonical_tenant_id?.toString().trim() ||
    context?.user?.tenant_id?.toString().trim() ||
    context?.tenant?.id?.toString().trim() ||
    context?.tenant?.tenant_id?.toString().trim() ||
    firstMembership?.tenant_id?.toString().trim() ||
    firstMembership?.id?.toString().trim() ||
    ''
  )
}

const normalizeTenantSummary = tenant => {
  const unwrappedTenant =
    tenant?.data && !Array.isArray(tenant.data) && typeof tenant.data === 'object'
      ? tenant.data
      : tenant
  const organizationName =
    unwrappedTenant?.name?.toString().trim() ||
    unwrappedTenant?.organization_name?.toString().trim() ||
    organizationNameFromAuthContext()
  const tenantId =
    unwrappedTenant?.id?.toString().trim() ||
    unwrappedTenant?.tenant_id?.toString().trim() ||
    unwrappedTenant?.organization_id?.toString().trim() ||
    tenantIdFromAuthContext()

  if (!organizationName && !tenantId) {
    return unwrappedTenant
  }

  return {
    ...(unwrappedTenant && typeof unwrappedTenant === 'object'
      ? unwrappedTenant
      : {}),
    id: unwrappedTenant?.id || tenantId,
    tenant_id: unwrappedTenant?.tenant_id || tenantId,
    name: unwrappedTenant?.name || organizationName,
    organization_name: unwrappedTenant?.organization_name || organizationName,
  }
}

export const getTenantRequestHeaders = idToken => {
  const headers = {
    Authorization: `Bearer ${idToken}`,
    'Content-Type': 'application/json',
  }

  const activeTenantId = isClient() ? tenantIdFromAuthContext() : ''

  if (activeTenantId) {
    headers['X-Tenant-ID'] = activeTenantId
  }

  return headers
}

export const fetchCurrentTenantSummary = async () => {
  if (!isClient()) {
    return null
  }

  const idToken = globalThis.localStorage.getItem('idToken')?.trim()
  if (!idToken) {
    return null
  }

  const response = await fetch(`${useApiV1BaseUrl()}/me/tenant`, {
    method: 'GET',
    headers: getTenantRequestHeaders(idToken),
  })

  if (!response.ok) {
    throw new Error(`Failed to load tenant: ${response.status}`)
  }

  const tenant = normalizeTenantSummary(await response.json())
  const organizationName =
    tenant?.name?.toString().trim() ||
    tenant?.organization_name?.toString().trim() ||
    ''

  if (organizationName) {
    persistOrganizationName(organizationName)
  }

  if (tenant?.id) {
    globalThis.localStorage.setItem('activeTenantId', tenant.id)
  }

  return tenant
}
