import { beforeEach, describe, expect, it } from 'vitest'
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { getPreferredTenantId } from '~/utils/tenantAuthContext'

const frontendRoot = resolve(__dirname, '../..')

describe('tenant auth context', () => {
  beforeEach(() => {
    localStorage.clear()
  })

  it('uses the explicit active tenant for auth requests', () => {
    localStorage.setItem('activeTenantId', 'tenant-selected')

    expect(getPreferredTenantId()).toBe('tenant-selected')
  })

  it('falls back to the cached backend auth context', () => {
    localStorage.setItem(
      'backendAuthContext',
      JSON.stringify({
        active_tenant_id: 'tenant-from-context',
      }),
    )

    expect(getPreferredTenantId()).toBe('tenant-from-context')
  })

  it('attaches the selected tenant to shared API requests', () => {
    const source = readFileSync(resolve(frontendRoot, 'plugins/api.client.ts'), 'utf8')

    expect(source).toContain("import { getPreferredTenantId } from '~/utils/tenantAuthContext'")
    expect(source).toContain("config.headers['X-Tenant-ID'] = preferredTenantId")
  })
})
