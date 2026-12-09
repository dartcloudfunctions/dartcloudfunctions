import { flushPromises, mount } from '@vue/test-utils'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import GcpWifSetup from '~/components/shared/GcpWifSetup.vue'

const apiBaseUrl = 'https://api.test'

vi.mock('~/composables/useApiBaseUrl', () => ({
  useApiBaseUrl: () => apiBaseUrl,
}))

describe('GcpWifSetup', () => {
  beforeEach(() => {
    vi.clearAllMocks()
    localStorage.clear()
    localStorage.setItem('idToken', 'id-token')
    vi.stubGlobal('fetch', vi.fn())
    vi.stubGlobal('navigator', {
      clipboard: {
        writeText: vi.fn().mockResolvedValue(undefined),
      },
    })
  })

  const findButtonByText = (wrapper, text) => {
    return wrapper.findAll('button').find((node) => node.text().trim() === text)
  }

  it('saves setup and verifies through the GCP WIF endpoints', async () => {
    globalThis.fetch
      .mockResolvedValueOnce({
        ok: true,
        json: vi.fn().mockResolvedValue({
          success: true,
          message: 'GCP Workload Identity integration saved.',
          nextStep: {
            setupCommand:
              'gcloud iam service-accounts add-iam-policy-binding \\\n' +
              '  dcf-worker@venturseed-website-dev.iam.gserviceaccount.com \\\n' +
              '  --member="serviceAccount:flux-gsa-dcf-dev@aortem-prod.iam.gserviceaccount.com" \\\n' +
              '  --role="roles/iam.serviceAccountTokenCreator"',
            verifyEndpoint: '/projects/project-123/integrations/gcp/wif/verify',
            verifyBody: {
              gcpProjectId: 'venturseed-website-dev',
              serviceAccountEmail:
                'dcf-worker@venturseed-website-dev.iam.gserviceaccount.com',
            },
          },
        }),
      })
      .mockResolvedValueOnce({
        ok: true,
        json: vi.fn().mockResolvedValue({
          success: true,
          message: 'GCP connected successfully',
        }),
      })

    const wrapper = mount(GcpWifSetup, {
      props: {
        projectId: 'project-123',
      },
    })

    await wrapper.get('[data-testid="gcp-project-id"]').setValue('venturseed-website-dev')
    await wrapper
      .get('[data-testid="gcp-service-account"]')
      .setValue('dcf-worker@venturseed-website-dev.iam.gserviceaccount.com')
    await findButtonByText(wrapper, 'Save Setup').trigger('click')
    await flushPromises()

    expect(globalThis.fetch).toHaveBeenNthCalledWith(
      1,
      `${apiBaseUrl}/api/v1/projects/project-123/integrations/gcp/wif/connect`,
      expect.objectContaining({
        method: 'POST',
        body: JSON.stringify({
          gcpProjectId: 'venturseed-website-dev',
          serviceAccountEmail:
            'dcf-worker@venturseed-website-dev.iam.gserviceaccount.com',
        }),
      }),
    )

    expect(wrapper.text()).toContain('serviceAccountTokenCreator')
    expect(wrapper.text()).toContain(
      'flux-gsa-dcf-dev@aortem-prod.iam.gserviceaccount.com',
    )

    await findButtonByText(wrapper, 'Continue to Verification').trigger('click')
    await flushPromises()
    await findButtonByText(wrapper, 'Verify Connection').trigger('click')
    await flushPromises()

    expect(globalThis.fetch).toHaveBeenNthCalledWith(
      2,
      `${apiBaseUrl}/api/v1/projects/project-123/integrations/gcp/wif/verify`,
      expect.objectContaining({
        method: 'POST',
        body: JSON.stringify({
          gcpProjectId: 'venturseed-website-dev',
          serviceAccountEmail:
            'dcf-worker@venturseed-website-dev.iam.gserviceaccount.com',
        }),
      }),
    )

    expect(JSON.stringify(globalThis.fetch.mock.calls)).not.toContain(
      '/integrations/azure/wif/verify',
    )
    expect(wrapper.emitted('verified')).toBeTruthy()
    expect(wrapper.text()).toContain('GCP connected successfully')
  })

  it('resumes pending setup and still verifies through the GCP endpoint', async () => {
    globalThis.fetch.mockResolvedValueOnce({
      ok: false,
      json: vi.fn().mockResolvedValue({
        success: false,
        error: 'GCP project "venturseed-website-dev" not found.',
      }),
    })

    const wrapper = mount(GcpWifSetup, {
      props: {
        projectId: 'project-123',
        pendingVerification: true,
        initialGcpProjectId: 'venturseed-website-dev',
        initialServiceAccountEmail:
          'dcf-worker@venturseed-website-dev.iam.gserviceaccount.com',
      },
    })

    await findButtonByText(wrapper, 'Continue to Verification').trigger('click')
    await flushPromises()
    await findButtonByText(wrapper, 'Verify Connection').trigger('click')
    await flushPromises()

    expect(globalThis.fetch).toHaveBeenCalledWith(
      `${apiBaseUrl}/api/v1/projects/project-123/integrations/gcp/wif/verify`,
      expect.objectContaining({
        method: 'POST',
        body: JSON.stringify({
          gcpProjectId: 'venturseed-website-dev',
          serviceAccountEmail:
            'dcf-worker@venturseed-website-dev.iam.gserviceaccount.com',
        }),
      }),
    )
    expect(JSON.stringify(globalThis.fetch.mock.calls)).not.toContain(
      '/integrations/azure/wif/verify',
    )
    expect(wrapper.text()).toContain('GCP project "venturseed-website-dev" not found.')
    expect(wrapper.get('[data-testid="gcp-verify-project-id"]').element.value).toBe(
      'venturseed-website-dev',
    )
    expect(wrapper.get('[data-testid="gcp-verify-service-account"]').element.value).toBe(
      'dcf-worker@venturseed-website-dev.iam.gserviceaccount.com',
    )
  })

  it('renders token creator remediation when verify returns structured guidance', async () => {
    globalThis.fetch.mockResolvedValueOnce({
      ok: false,
      json: vi.fn().mockResolvedValue({
        success: false,
        error:
          'GCP cannot impersonate your service account. Grant Service Account Token Creator to the DCF runtime identity and retry verification.',
        errorCode: 'TOKEN_CREATOR_MISSING',
        guidance: {
          title: 'Service Account Impersonation Permission Missing',
          message:
            'DCF cannot impersonate your service account. You need to grant Service Account Token Creator permission.',
          command:
            'gcloud iam service-accounts add-iam-policy-binding \\\n' +
            '  dcf-worker@venturseed-website-dev.iam.gserviceaccount.com \\\n' +
            '  --member="serviceAccount:flux-gsa-dcf-dev@aortem-prod.iam.gserviceaccount.com" \\\n' +
            '  --role="roles/iam.serviceAccountTokenCreator"',
          missingPermission: 'iam.serviceAccounts.getAccessToken',
        },
      }),
    })

    const wrapper = mount(GcpWifSetup, {
      props: {
        projectId: 'project-123',
        pendingVerification: true,
        initialGcpProjectId: 'venturseed-website-dev',
        initialServiceAccountEmail:
          'dcf-worker@venturseed-website-dev.iam.gserviceaccount.com',
      },
    })

    await findButtonByText(wrapper, 'Continue to Verification').trigger('click')
    await flushPromises()
    await findButtonByText(wrapper, 'Verify Connection').trigger('click')
    await flushPromises()

    expect(wrapper.text()).toContain('Service Account Impersonation Permission Missing')
    expect(wrapper.text()).toContain('iam.serviceAccounts.getAccessToken')
    expect(wrapper.text()).toContain('serviceAccountTokenCreator')
    expect(wrapper.text()).toContain(
      'flux-gsa-dcf-dev@aortem-prod.iam.gserviceaccount.com',
    )
  })
})
