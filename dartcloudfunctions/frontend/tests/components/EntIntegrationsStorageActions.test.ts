import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { describe, expect, it } from 'vitest'

const componentPath = resolve(
  process.cwd(),
  'components/enterprise/EntIntegrations.vue',
)
const bucketComposablePath = resolve(
  process.cwd(),
  'composables/useBucketIntegration.js',
)

describe('EntIntegrations storage actions', () => {
  it('renders a single reconfigure storage action from the shared configured state', () => {
    const source = readFileSync(componentPath, 'utf8')
    const reconfigureLabels = source.match(/Reconfigure Storage/g) ?? []

    expect(reconfigureLabels).toHaveLength(1)
    expect(source).toContain('Storage Configured')
    expect(source).toContain('provider-reconfigure-storage')
  })

  it('uses tenant-aware headers for project and integration requests', () => {
    const source = readFileSync(componentPath, 'utf8')
    const bucketSource = readFileSync(bucketComposablePath, 'utf8')

    expect(source).toContain('getTenantRequestHeaders')
    expect(source).toContain("window.addEventListener('dcf:active-tenant-changed'")
    expect(source).toContain('resetTenantScopedProjectState')
    expect(source).toContain('headers: tenantHeaders')
    expect(source).toContain('headers: getTenantHeaders()')
    expect(source).not.toMatch(/Authorization:\s*authHeader/)
    expect(source).not.toContain("Authorization: `Bearer ${localStorage.getItem('idToken')}`")

    expect(bucketSource).toContain('getTenantRequestHeaders')
    expect(bucketSource).toContain('headers: tenantHeaders')
    expect(bucketSource).not.toMatch(/Authorization:\s*authHeader/)
  })
})
