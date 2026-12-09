import { beforeEach, describe, expect, it, vi } from 'vitest'

vi.mock('~/composables/useApiBaseUrl', () => ({
  useApiV1BaseUrl: () => 'https://api.test/api/v1',
}))

describe('tenant workspace context', () => {
  beforeEach(() => {
    vi.resetModules()
    vi.clearAllMocks()
    localStorage.clear()
    localStorage.setItem('idToken', 'id-token')
    vi.stubGlobal('fetch', vi.fn())
  })

  it('loads memberships and lets the user switch active tenants', async () => {
    globalThis.fetch.mockResolvedValueOnce({
      ok: true,
      json: vi.fn().mockResolvedValue({
        data: [
          {
            tenant_id: 'tenant-sandbox',
            tenant_name: 'Sandbox Workspace',
            role: 'owner',
          },
          {
            tenant_id: 'tenant-enhance',
            tenant_name: 'Enhance Workspace',
            role: 'admin',
            subscription: {
              plan: 'enhanced',
              status: 'active',
            },
          },
        ],
      }),
    })

    const { useTenant } = await import('~/composables/useTenant')
    const { fetchTenantMemberships, selectTenant, tenantMemberships } = useTenant()

    await fetchTenantMemberships({ force: true })
    localStorage.setItem('project_created', JSON.stringify({ id: 'old-project' }))
    localStorage.setItem('function_created', JSON.stringify({ id: 'old-function' }))

    const dispatchSpy = vi.spyOn(window, 'dispatchEvent')
    const selectedTenant = selectTenant('tenant-enhance')

    expect(tenantMemberships.value).toHaveLength(2)
    expect(selectedTenant).toEqual(
      expect.objectContaining({
        id: 'tenant-enhance',
        name: 'Enhance Workspace',
      }),
    )
    expect(localStorage.getItem('activeTenantId')).toBe('tenant-enhance')
    expect(localStorage.getItem('activeTenantRole')).toBe('admin')
    expect(localStorage.getItem('project_created')).toBeNull()
    expect(localStorage.getItem('function_created')).toBeNull()
    expect(JSON.parse(localStorage.getItem('backendAuthContext') || '{}')).toEqual(
      expect.objectContaining({
        active_tenant_id: 'tenant-enhance',
        active_tenant_name: 'Enhance Workspace',
        active_tenant_role: 'admin',
        active_tenant_subscription: {
          plan: 'enhanced',
          status: 'active',
        },
        subscription: {
          plan: 'enhanced',
          status: 'active',
        },
      }),
    )
    expect(dispatchSpy).toHaveBeenCalledWith(
      expect.objectContaining({
        type: 'dcf:active-tenant-changed',
      }),
    )
  })

  it('sends the selected tenant when refreshing the active tenant summary', async () => {
    localStorage.setItem('activeTenantId', 'tenant-enhance')
    globalThis.fetch.mockResolvedValueOnce({
      ok: true,
      json: vi.fn().mockResolvedValue({
        id: 'tenant-enhance',
        name: 'Enhance Workspace',
      }),
    })

    const { useTenant } = await import('~/composables/useTenant')
    const { fetchTenant } = useTenant()

    await fetchTenant({ force: true })

    expect(globalThis.fetch).toHaveBeenCalledWith(
      'https://api.test/api/v1/me/tenant',
      expect.objectContaining({
        headers: expect.objectContaining({
          Authorization: 'Bearer id-token',
          'X-Tenant-ID': 'tenant-enhance',
        }),
      }),
    )
  })
})
