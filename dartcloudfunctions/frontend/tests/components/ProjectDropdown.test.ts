import { flushPromises, mount } from '@vue/test-utils'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import ProjectDropdown from '~/components/shared/ProjectDropdown.vue'

vi.mock('~/composables/useApiBaseUrl', () => ({
  useApiV1BaseUrl: () => 'https://api.test/api/v1',
}))

describe('ProjectDropdown', () => {
  beforeEach(() => {
    vi.clearAllMocks()
    localStorage.clear()
    localStorage.setItem('idToken', 'id-token')
    vi.stubGlobal('fetch', vi.fn())
  })

  it('requires confirmation and selects a remaining project after deletion', async () => {
    const firstProject = {
      id: 'project-1',
      project_name: 'First Project',
      organization_name: 'Acme Corp',
    }
    const secondProject = {
      id: 'project-2',
      project_name: 'Second Project',
      organization_name: 'Acme Corp',
    }
    setTenantContext()
    globalThis.fetch
      .mockResolvedValueOnce(jsonResponse({ data: tenantSummary() }))
      .mockResolvedValueOnce(jsonResponse({ data: [firstProject, secondProject] }))
      .mockResolvedValueOnce(
        jsonResponse({
          data: { deleted_id: 'project-1', deleted_integrations: 0 },
        }),
      )

    const wrapper = mount(ProjectDropdown, {
      props: { initialProject: firstProject },
    })
    await flushPromises()

    await wrapper.get('[data-tour="project-selector"]').trigger('click')
    await wrapper.get('[data-testid="delete-project-project-1"]').trigger('click')
    expect(wrapper.get('[data-testid="delete-project-modal"]').text()).toContain('First Project')
    expect(
      globalThis.fetch.mock.calls.filter(([, options]) => options?.method === 'DELETE'),
    ).toHaveLength(0)

    await wrapper.get('[data-testid="confirm-delete-project"]').trigger('click')
    await flushPromises()

    expect(globalThis.fetch).toHaveBeenLastCalledWith(
      'https://api.test/api/v1/delete-project',
      expect.objectContaining({
        method: 'DELETE',
        body: JSON.stringify({
          project_id: 'project-1',
          confirm_integration_removal: false,
        }),
      }),
    )
    expect(wrapper.find('[data-testid="delete-project-modal"]').exists()).toBe(false)
    expect(wrapper.text()).not.toContain('First Project')
    expect(localStorage.getItem('project_created')).toBe(JSON.stringify(secondProject))
    expect(wrapper.emitted('selected')?.at(-1)).toEqual([secondProject])
  })

  it('asks for explicit confirmation before removing cloud integrations', async () => {
    const project = {
      id: 'project-1',
      project_name: 'Integrated Project',
      organization_name: 'Acme Corp',
    }
    setTenantContext()
    globalThis.fetch
      .mockResolvedValueOnce(jsonResponse({ data: tenantSummary() }))
      .mockResolvedValueOnce(jsonResponse({ data: [project] }))
      .mockResolvedValueOnce(
        jsonResponse(
          {
            error: {
              code: 'PROJECT_INTEGRATIONS_CONFIRMATION_REQUIRED',
              message: 'Saved integration configuration will be removed; cloud resources remain.',
              integration_count: 2,
              providers: ['azure', 'gcp'],
            },
          },
          false,
          409,
        ),
      )
      .mockResolvedValueOnce(jsonResponse({ data: { deleted_id: 'project-1' } }))

    const wrapper = mount(ProjectDropdown, {
      props: { initialProject: project },
    })
    await flushPromises()
    await wrapper.get('[data-tour="project-selector"]').trigger('click')
    await wrapper.get('[data-testid="delete-project-project-1"]').trigger('click')
    await wrapper.get('[data-testid="confirm-delete-project"]').trigger('click')
    await flushPromises()

    expect(wrapper.get('[data-testid="integration-warning"]').text()).toContain('azure, gcp')
    expect(wrapper.get('[data-testid="confirm-delete-project"]').text()).toBe(
      'Confirm Delete Project',
    )

    await wrapper.get('[data-testid="confirm-delete-project"]').trigger('click')
    await flushPromises()
    const secondDelete = globalThis.fetch.mock.calls.at(-1)
    expect(JSON.parse(secondDelete[1].body)).toEqual({
      project_id: 'project-1',
      confirm_integration_removal: true,
    })
    expect(wrapper.emitted('selected')?.at(-1)).toEqual([null])
    expect(localStorage.getItem('project_created')).toBeNull()
  })

  it('shows the backend conflict and keeps a project with functions', async () => {
    const project = {
      id: 'project-1',
      project_name: 'Busy Project',
      organization_name: 'Acme Corp',
    }
    setTenantContext()
    globalThis.fetch
      .mockResolvedValueOnce(jsonResponse({ data: tenantSummary() }))
      .mockResolvedValueOnce(jsonResponse({ data: [project] }))
      .mockResolvedValueOnce(
        jsonResponse(
          {
            error: {
              code: 'PROJECT_HAS_FUNCTIONS',
              message: 'Please undeploy and delete all functions before deleting the project.',
              function_count: 1,
            },
          },
          false,
          409,
        ),
      )

    const wrapper = mount(ProjectDropdown, {
      props: { initialProject: project },
    })
    await flushPromises()
    await wrapper.get('[data-tour="project-selector"]').trigger('click')
    await wrapper.get('[data-testid="delete-project-project-1"]').trigger('click')
    await wrapper.get('[data-testid="confirm-delete-project"]').trigger('click')
    await flushPromises()

    expect(wrapper.get('[data-testid="delete-project-error"]').text()).toContain(
      'undeploy and delete all functions',
    )
    expect(wrapper.get('[data-testid="delete-project-modal"]').exists()).toBe(true)
  })

  it('cancels without sending a delete request', async () => {
    const project = {
      id: 'project-1',
      project_name: 'Keep Project',
      organization_name: 'Acme Corp',
    }
    setTenantContext()
    globalThis.fetch
      .mockResolvedValueOnce(jsonResponse({ data: tenantSummary() }))
      .mockResolvedValueOnce(jsonResponse({ data: [project] }))

    const wrapper = mount(ProjectDropdown, {
      props: { initialProject: project },
    })
    await flushPromises()
    await wrapper.get('[data-tour="project-selector"]').trigger('click')
    await wrapper.get('[data-testid="delete-project-project-1"]').trigger('click')
    await wrapper
      .get('[data-testid="delete-project-modal"]')
      .findAll('button')
      .find((button) => button.text() === 'Cancel')
      .trigger('click')

    expect(wrapper.find('[data-testid="delete-project-modal"]').exists()).toBe(false)
    expect(
      globalThis.fetch.mock.calls.filter(([, options]) => options?.method === 'DELETE'),
    ).toHaveLength(0)
  })

  it('disables confirmation while a delete request is in flight', async () => {
    const project = {
      id: 'project-1',
      project_name: 'Slow Project',
      organization_name: 'Acme Corp',
    }
    let resolveDelete
    const pendingDelete = new Promise((resolve) => {
      resolveDelete = resolve
    })
    setTenantContext()
    globalThis.fetch
      .mockResolvedValueOnce(jsonResponse({ data: tenantSummary() }))
      .mockResolvedValueOnce(jsonResponse({ data: [project] }))
      .mockReturnValueOnce(pendingDelete)

    const wrapper = mount(ProjectDropdown, {
      props: { initialProject: project },
    })
    await flushPromises()
    await wrapper.get('[data-tour="project-selector"]').trigger('click')
    await wrapper.get('[data-testid="delete-project-project-1"]').trigger('click')
    await wrapper.get('[data-testid="confirm-delete-project"]').trigger('click')

    expect(
      wrapper.get('[data-testid="confirm-delete-project"]').attributes('disabled'),
    ).toBeDefined()
    expect(
      globalThis.fetch.mock.calls.filter(([, options]) => options?.method === 'DELETE'),
    ).toHaveLength(1)

    resolveDelete(jsonResponse({ data: { deleted_id: 'project-1' } }))
    await flushPromises()
  })

  it('derives the organization from backend auth context before creating a project', async () => {
    localStorage.setItem(
      'backendAuthContext',
      JSON.stringify({
        active_tenant_id: 'tenant-123',
        active_tenant_name: 'Acme Corp',
      }),
    )

    globalThis.fetch
      .mockResolvedValueOnce({
        ok: true,
        json: vi.fn().mockResolvedValue({
          data: [],
        }),
      })
      .mockResolvedValueOnce({
        ok: true,
        json: vi.fn().mockResolvedValue({
          data: [],
        }),
      })
      .mockResolvedValueOnce({
        ok: true,
        json: vi.fn().mockResolvedValue({
          data: {
            canCreateMore: true,
          },
        }),
      })
      .mockResolvedValueOnce({
        ok: true,
        json: vi.fn().mockResolvedValue({
          data: {
            id: 'project-123',
            project_name: 'Acme Project',
            organization_name: 'Acme Corp',
          },
        }),
      })

    const wrapper = mount(ProjectDropdown)
    await flushPromises()

    await wrapper.get('[data-tour="project-selector"]').trigger('click')
    await wrapper
      .findAll('button')
      .find((node) => node.text().includes('Create new project'))
      .trigger('click')
    await wrapper.get('input[type="text"]').setValue('Acme Project')
    await wrapper
      .findAll('button')
      .find((node) => node.text() === 'Create Project')
      .trigger('click')
    await flushPromises()

    expect(localStorage.getItem('current_organization')).toBe('Acme Corp')
    expect(localStorage.getItem('organization_name')).toBe('Acme Corp')
    expect(globalThis.fetch).toHaveBeenNthCalledWith(
      3,
      'https://api.test/api/v1/projects-usage/Acme%20Corp',
      expect.objectContaining({
        headers: expect.objectContaining({
          Authorization: 'Bearer id-token',
          'X-Tenant-ID': 'tenant-123',
        }),
      }),
    )
    expect(globalThis.fetch).toHaveBeenNthCalledWith(
      4,
      'https://api.test/api/v1/create-projects',
      expect.objectContaining({
        method: 'POST',
        headers: expect.objectContaining({
          Authorization: 'Bearer id-token',
          'X-Tenant-ID': 'tenant-123',
        }),
        body: JSON.stringify({
          organization_name: 'Acme Corp',
          tenant_id: 'tenant-123',
          project_name: 'Acme Project',
        }),
      }),
    )
  })
})

const tenantSummary = () => ({ id: 'tenant-123', name: 'Acme Corp' })

const setTenantContext = () => {
  localStorage.setItem(
    'backendAuthContext',
    JSON.stringify({
      active_tenant_id: 'tenant-123',
      active_tenant_name: 'Acme Corp',
    }),
  )
}

const jsonResponse = (body, ok = true, status = 200) => ({
  ok,
  status,
  json: vi.fn().mockResolvedValue(body),
})
