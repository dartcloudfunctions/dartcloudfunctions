import { ref } from 'vue'
import { useApiV1BaseUrl } from '~/composables/useApiBaseUrl'

const tenant = ref(null)
const tenantMemberships = ref([])
const tenantLoading = ref(false)
const tenantMembershipsLoading = ref(false)
const tenantError = ref('')
const tenantMembershipsError = ref('')
let tenantRequest = null
let tenantMembershipsRequest = null

const isClient = () => typeof window !== 'undefined'

const unwrapData = payload => {
  if (!payload || typeof payload !== 'object') return payload
  return payload.data || payload
}

const normalizeTenant = payload => {
  if (!payload) return null

  const data = unwrapData(payload)
  if (!data || typeof data !== 'object') return null

  return {
    id: data.id || data.tenant_id || data.organization_id || '',
    name: data.name || data.tenant_name || data.organization_name || '',
    ownerId: data.owner_id || '',
    createdAt: data.created_at || null,
    updatedAt: data.updated_at || null,
    raw: data,
  }
}

const normalizeTenantMembership = payload => {
  if (!payload || typeof payload !== 'object') return null

  const data = unwrapData(payload)
  const nestedTenant =
    data.tenant && typeof data.tenant === 'object' ? data.tenant : {}
  const id =
    data.tenant_id ||
    data.id ||
    data.organization_id ||
    nestedTenant.id ||
    nestedTenant.tenant_id ||
    ''

  if (!id) return null

  const name =
    data.tenant_name ||
    data.name ||
    data.organization_name ||
    nestedTenant.name ||
    nestedTenant.tenant_name ||
    ''
  const subscription =
    data.subscription ||
    data.tenant_subscription ||
    data.active_tenant_subscription ||
    nestedTenant.subscription ||
    (data.plan
      ? {
          plan: data.plan,
          status: data.status || data.subscription_status || 'active',
        }
      : null)

  return {
    id,
    tenant_id: id,
    name,
    tenant_name: name,
    subscription,
    role: data.role || data.tenant_role || data.active_tenant_role || '',
    joined_at: data.joined_at || null,
    owner_id: data.owner_id || nestedTenant.owner_id || '',
    raw: data,
  }
}

const readMembershipsFromPayload = payload => {
  const data = unwrapData(payload)
  if (Array.isArray(data)) return data
  if (Array.isArray(data?.tenants)) return data.tenants
  if (Array.isArray(data?.memberships)) return data.memberships
  if (Array.isArray(payload?.tenants)) return payload.tenants
  return []
}

const readJsonStorage = key => {
  if (!isClient()) return null

  try {
    const raw = globalThis.localStorage.getItem(key)
    return raw ? JSON.parse(raw) : null
  } catch (_) {
    globalThis.localStorage.removeItem(key)
    return null
  }
}

const writeBackendAuthContext = updates => {
  if (!isClient()) return

  const existing = readJsonStorage('backendAuthContext') || {}
  globalThis.localStorage.setItem(
    'backendAuthContext',
    JSON.stringify({
      ...existing,
      ...updates,
    }),
  )
}

const persistTenant = (currentTenant, { updateCanonical = false } = {}) => {
  if (!isClient() || !currentTenant) return

  globalThis.localStorage.setItem('currentTenant', JSON.stringify(currentTenant))

  if (currentTenant.id) {
    globalThis.localStorage.setItem('activeTenantId', currentTenant.id)
    if (updateCanonical || !globalThis.localStorage.getItem('canonicalTenantId')) {
      globalThis.localStorage.setItem('canonicalTenantId', currentTenant.id)
    }
  }

  if (currentTenant.name) {
    globalThis.localStorage.setItem('current_organization', currentTenant.name)
    globalThis.localStorage.setItem('organization_name', currentTenant.name)
  }
}

const persistTenantMemberships = memberships => {
  if (!isClient()) return []

  const normalizedMemberships = (memberships || [])
    .map(normalizeTenantMembership)
    .filter(Boolean)

  tenantMemberships.value = normalizedMemberships
  globalThis.localStorage.setItem(
    'tenantMemberships',
    JSON.stringify(normalizedMemberships),
  )
  writeBackendAuthContext({ tenants: normalizedMemberships })

  return normalizedMemberships
}

const clearTenantScopedWorkspaceState = () => {
  if (!isClient()) return

  const keys = [
    'project_created',
    'function_created',
    'edit_mode',
    'edit_function',
    'funcName',
    'funcDescription',
    'access',
    'uploadedFunctionContent',
    'uploadedFunctionName',
    'uploadedDockerContent',
    'uploadedDockerName',
    'uploadedYamlContent',
    'uploadedYamlName',
    'runtimeVersion',
  ]

  keys.forEach(key => globalThis.localStorage.removeItem(key))
}

const clearTenant = () => {
  tenant.value = null
  tenantMemberships.value = []
  tenantError.value = ''
  tenantMembershipsError.value = ''
  if (!isClient()) return

  globalThis.localStorage.removeItem('currentTenant')
  globalThis.localStorage.removeItem('tenantMemberships')
}

const hydrateTenantFromStorage = () => {
  if (!isClient() || tenant.value) return tenant.value

  const storedTenant = readJsonStorage('currentTenant')
  if (storedTenant) {
    const parsedTenant = normalizeTenant(storedTenant)
    if (parsedTenant) {
      tenant.value = parsedTenant
      return tenant.value
    }
  }

  return tenant.value
}

const hydrateTenantMembershipsFromStorage = () => {
  if (!isClient() || tenantMemberships.value.length > 0) {
    return tenantMemberships.value
  }

  const storedMemberships =
    readJsonStorage('tenantMemberships') ||
    readJsonStorage('backendAuthContext')?.tenants ||
    []

  tenantMemberships.value = (storedMemberships || [])
    .map(normalizeTenantMembership)
    .filter(Boolean)

  return tenantMemberships.value
}

const selectTenant = nextTenant => {
  if (!isClient()) return null

  hydrateTenantMembershipsFromStorage()

  const normalizedTenant =
    typeof nextTenant === 'string'
      ? tenantMemberships.value.find(membership => membership.id === nextTenant)
      : normalizeTenantMembership(nextTenant)

  if (!normalizedTenant?.id) return null

  const previousTenantId = globalThis.localStorage
    .getItem('activeTenantId')
    ?.trim()

  if (previousTenantId && previousTenantId !== normalizedTenant.id) {
    clearTenantScopedWorkspaceState()
  }

  const selectedTenant = {
    id: normalizedTenant.id,
    name: normalizedTenant.name,
    ownerId: normalizedTenant.owner_id || '',
    raw: normalizedTenant.raw || normalizedTenant,
  }

  tenant.value = selectedTenant
  persistTenant(selectedTenant, { updateCanonical: false })

  if (normalizedTenant.role) {
    globalThis.localStorage.setItem('activeTenantRole', normalizedTenant.role)
  }

  const contextUpdates = {
    active_tenant_id: normalizedTenant.id,
    active_tenant_name: normalizedTenant.name,
    active_tenant_role: normalizedTenant.role || '',
    tenants: tenantMemberships.value,
  }

  if (normalizedTenant.subscription) {
    contextUpdates.active_tenant_subscription = normalizedTenant.subscription
    contextUpdates.subscription = normalizedTenant.subscription
  }

  writeBackendAuthContext(contextUpdates)

  globalThis.window.dispatchEvent(
    new CustomEvent('dcf:active-tenant-changed', {
      detail: selectedTenant,
    }),
  )

  return selectedTenant
}

const tenantRequestHeaders = idToken => {
  const headers = {
    Authorization: `Bearer ${idToken}`,
    'Content-Type': 'application/json',
  }
  const activeTenantId = isClient()
    ? globalThis.localStorage.getItem('activeTenantId')?.trim()
    : ''

  if (activeTenantId) {
    headers['X-Tenant-ID'] = activeTenantId
  }

  return headers
}

const fetchTenant = async ({ force = false } = {}) => {
  if (!isClient()) return null

  if (!force) {
    const cachedTenant = hydrateTenantFromStorage()
    if (cachedTenant?.id && cachedTenant?.name) {
      tenantError.value = ''
      return cachedTenant
    }
  }

  if (tenantRequest && !force) {
    return tenantRequest
  }

  const idToken = globalThis.localStorage.getItem('idToken')
  if (!idToken) {
    tenantError.value = 'Authentication token not found.'
    return tenant.value
  }

  tenantLoading.value = true
  tenantError.value = ''

  tenantRequest = fetch(`${useApiV1BaseUrl()}/me/tenant`, {
    method: 'GET',
    headers: tenantRequestHeaders(idToken),
  })
    .then(async response => {
      if (response.status === 404) {
        clearTenant()
        tenantError.value = 'No tenant is associated with this account yet.'
        return null
      }

      if (!response.ok) {
        throw new Error(`Failed to load tenant: ${response.status}`)
      }

      const payload = await response.json().catch(() => null)
      const nextTenant = normalizeTenant(payload)

      if (!nextTenant) {
        clearTenant()
        tenantError.value = 'Tenant information is unavailable right now.'
        return null
      }

      tenant.value = nextTenant
      persistTenant(nextTenant, {
        updateCanonical: !globalThis.localStorage.getItem('canonicalTenantId'),
      })
      return nextTenant
    })
    .catch(error => {
      tenantError.value = error.message || 'Failed to load tenant.'
      return tenant.value
    })
    .finally(() => {
      tenantLoading.value = false
      tenantRequest = null
    })

  return tenantRequest
}

const fetchTenantMemberships = async ({ force = false } = {}) => {
  if (!isClient()) return []

  if (!force) {
    const cachedMemberships = hydrateTenantMembershipsFromStorage()
    if (cachedMemberships.length > 0) {
      tenantMembershipsError.value = ''
      return cachedMemberships
    }
  }

  if (tenantMembershipsRequest && !force) {
    return tenantMembershipsRequest
  }

  const idToken = globalThis.localStorage.getItem('idToken')
  if (!idToken) {
    tenantMembershipsError.value = 'Authentication token not found.'
    return tenantMemberships.value
  }

  tenantMembershipsLoading.value = true
  tenantMembershipsError.value = ''

  tenantMembershipsRequest = fetch(`${useApiV1BaseUrl()}/me/tenants`, {
    method: 'GET',
    headers: tenantRequestHeaders(idToken),
  })
    .then(async response => {
      if (!response.ok) {
        throw new Error(`Failed to load tenant memberships: ${response.status}`)
      }

      const payload = await response.json().catch(() => null)
      const memberships = persistTenantMemberships(readMembershipsFromPayload(payload))
      const activeTenantId = globalThis.localStorage.getItem('activeTenantId')?.trim()

      if (activeTenantId && memberships.some(membership => membership.id === activeTenantId)) {
        selectTenant(activeTenantId)
      } else if (!tenant.value && memberships.length > 0) {
        selectTenant(memberships[0])
      }

      return memberships
    })
    .catch(error => {
      tenantMembershipsError.value =
        error.message || 'Failed to load tenant memberships.'
      return tenantMemberships.value
    })
    .finally(() => {
      tenantMembershipsLoading.value = false
      tenantMembershipsRequest = null
    })

  return tenantMembershipsRequest
}

export const useTenant = () => ({
  tenant,
  tenantMemberships,
  tenantLoading,
  tenantMembershipsLoading,
  tenantError,
  tenantMembershipsError,
  clearTenant,
  hydrateTenantFromStorage,
  hydrateTenantMembershipsFromStorage,
  persistTenantMemberships,
  selectTenant,
  fetchTenant,
  fetchTenantMemberships,
})
