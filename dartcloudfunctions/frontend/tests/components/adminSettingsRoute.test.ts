import { readFileSync } from 'node:fs'
import { dirname, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'
import { describe, expect, it } from 'vitest'

const frontendRoot = resolve(dirname(fileURLToPath(import.meta.url)), '../..')
const repoRoot = resolve(frontendRoot, '..')

describe('admin account settings route', () => {
  it('routes the profile menu into the native admin settings tab', () => {
    const navbar = readFileSync(
      resolve(repoRoot, 'admin/components/shared/DCFNavbar.vue'),
      'utf8',
    )
    const adminPage = readFileSync(resolve(repoRoot, 'admin/pages/admin.vue'), 'utf8')

    expect(navbar).toContain("router.push({ path: '/admin', query: { tab: 'settings' } })")
    expect(adminPage).toContain('settings: 4')
    expect(adminPage).toContain('<Settings v-if="activeButton === 4" />')
  })
})
