import { flushPromises, mount } from '@vue/test-utils'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import axios from 'axios'
import EnterpriseSettingsProviders from '~/components/enterprise/SettingsProviders.vue'
import SandboxSettingsProviders from '~/components/sandbox/SettingsProviders.vue'
import StandardSettingsProviders from '~/components/standard/SettingsProviders.vue'

vi.mock('axios', () => ({
  default: {
    get: vi.fn(),
  },
}))

vi.mock('~/composables/useApiBaseUrl', () => ({
  useApiBaseUrl: () => 'https://api.test',
}))

describe('AWS OIDC screen wiring', () => {
  beforeEach(() => {
    vi.clearAllMocks()
    localStorage.clear()
    localStorage.setItem('idToken', 'id-token')
    localStorage.setItem(
      'project_created',
      JSON.stringify({
        id: 'project-123',
        project_name: 'Project 123',
      }),
    )
    axios.get.mockResolvedValue({
      data: {
        data: [
          {
            id: 'project-123',
            project_name: 'Project 123',
          },
        ],
      },
    })
    vi.stubGlobal(
      'fetch',
      vi.fn().mockResolvedValue({
        ok: true,
        json: vi.fn().mockResolvedValue({
          success: true,
          integrations: [],
        }),
      }),
    )
  })

  it('renders the AWS OIDC flow instead of legacy credentials in the enterprise provider settings screen', async () => {
    const wrapper = mount(EnterpriseSettingsProviders)
    await flushPromises()

    await wrapper
      .findAll('button')
      .find((node) => node.text().includes('Add New Connection'))
      .trigger('click')

    const select = wrapper.get('select')
    await select.setValue('aws')
    await flushPromises()

    expect(wrapper.text()).toContain('AWS OIDC Setup')
    expect(wrapper.text()).not.toContain('Access Key ID')
    expect(wrapper.text()).not.toContain('Secret Access Key')
  })

  it.each([
    ['sandbox', SandboxSettingsProviders],
    ['standard', StandardSettingsProviders],
  ])('does not offer AWS as a provider option in the %s settings screen', async (_name, component) => {
    const wrapper = mount(component)
    await flushPromises()

    await wrapper
      .findAll('button')
      .find((node) => node.text().includes('Add New Connection'))
      .trigger('click')

    expect(wrapper.find('option[value="aws"]').exists()).toBe(false)
    expect(wrapper.text()).not.toContain('AWS OIDC Setup')
  })
})
