import { flushPromises, mount } from '@vue/test-utils'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import AwsOidcSetup from '~/components/shared/AwsOidcSetup.vue'

vi.mock('~/composables/useApiBaseUrl', () => ({
  useApiBaseUrl: () => 'https://api.test',
}))

describe('AwsOidcSetup', () => {
  beforeEach(() => {
    vi.clearAllMocks()
    localStorage.clear()
    localStorage.setItem('idToken', 'id-token')
    localStorage.setItem('activeTenantId', 'tenant-enhance')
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

  it('fetches and renders setup commands and supports copy actions', async () => {
    globalThis.fetch.mockResolvedValueOnce({
      ok: true,
      json: vi.fn().mockResolvedValue({
        success: true,
        setupCommands: {
          warnings: ['Confirm the token audience is sts.amazonaws.com.'],
          steps: [
            {
              step: 1,
              title: 'Confirm your AWS identity',
              description: 'Verify you are logged in as an IAM admin.',
              commands: ['aws sts get-caller-identity'],
            },
          ],
          finalStep: {
            title: 'Prepare your Role ARN for verification',
            description: 'Continue to verification to paste your IAM Role ARN.',
            roleArnFormat: 'arn:aws:iam::<ACCOUNT_ID>:role/dcf-gke-role',
          },
        },
      }),
    })

    const wrapper = mount(AwsOidcSetup, {
      props: {
        projectId: 'project-123',
      },
    })

    await wrapper.get('[data-testid="aws-oidc-fetch-step"] button').trigger('click')
    await flushPromises()

    expect(globalThis.fetch).toHaveBeenCalledWith(
      'https://api.test/api/v1/projects/project-123/integrations/aws/oidc/setup-commands',
      expect.objectContaining({
        method: 'GET',
        headers: expect.objectContaining({
          Authorization: 'Bearer id-token',
          'Content-Type': 'application/json',
          'X-Tenant-ID': 'tenant-enhance',
        }),
      }),
    )
    expect(wrapper.text()).toContain('Confirm your AWS identity')
    expect(wrapper.text()).toContain('Confirm the token audience is sts.amazonaws.com.')

    await wrapper
      .findAll('button')
      .find((node) => node.text() === 'Copy')
      .trigger('click')

    expect(navigator.clipboard.writeText).toHaveBeenCalledWith('aws sts get-caller-identity')
  })

  it('renders CloudFormation as the recommended setup path', async () => {
    globalThis.fetch.mockResolvedValueOnce({
      ok: true,
      json: vi.fn().mockResolvedValue({
        success: true,
        setupCommands: {
          recommendedSetup: 'cloudformation',
          cloudFormation: {
            filename: 'dartcloudfunctions-aws-onboarding.yaml',
            content: 'Resources:\\n  DcfOidcProvider:\\n    Type: AWS::IAM::OIDCProvider',
            deployCommand: 'aws cloudformation deploy --stack-name dartcloudfunctions-aws-integration',
            outputsRequiredByDcf: ['DcfRoleArn', 'ArtifactBucketName'],
            notes: ['Creates the OIDC provider and DCF role.'],
          },
          finalStep: {
            title: 'Prepare your Role ARN for verification',
            description: 'Continue to verification to paste your IAM Role ARN.',
            roleArnFormat: 'arn:aws:iam::<ACCOUNT_ID>:role/dcf-gke-role',
          },
          steps: [
            {
              step: 1,
              title: 'Confirm your AWS identity',
              description: 'Verify you are logged in as an IAM admin.',
              commands: ['aws sts get-caller-identity'],
            },
          ],
        },
      }),
    })

    const wrapper = mount(AwsOidcSetup, {
      props: {
        projectId: 'project-123',
      },
    })

    await wrapper.get('[data-testid="aws-oidc-fetch-step"] button').trigger('click')
    await flushPromises()

    expect(wrapper.get('[data-testid="aws-cloudformation-artifact"]').text()).toContain(
      'Recommended: CloudFormation setup',
    )
    expect(wrapper.text()).toContain('Copy deploy command')
    expect(wrapper.text()).toContain('DcfRoleArn, ArtifactBucketName')
    expect(wrapper.text()).toContain('Continue to verification to paste your IAM Role ARN.')
    expect(wrapper.text()).not.toContain('Paste the Role ARN from Step 4 into the DCF integration form below.')
    expect(wrapper.text()).not.toContain('Confirm your AWS identity')

    await findButtonByText(wrapper, 'Copy template').trigger('click')

    expect(navigator.clipboard.writeText).toHaveBeenCalledWith(
      'Resources:\\n  DcfOidcProvider:\\n    Type: AWS::IAM::OIDCProvider',
    )

    await findButtonByText(wrapper, 'Show advanced manual steps').trigger('click')

    expect(wrapper.text()).toContain('Confirm your AWS identity')
  })

  it('submits roleArn and region to the verify endpoint and emits verified', async () => {
    globalThis.fetch
      .mockResolvedValueOnce({
        ok: true,
        json: vi.fn().mockResolvedValue({
          success: true,
          setupCommands: {
            steps: [
              {
                step: 1,
                title: 'Create the role',
                description: 'Create your IAM role.',
                commands: ['aws iam create-role'],
              },
            ],
          },
        }),
      })
      .mockResolvedValueOnce({
        ok: true,
        json: vi.fn().mockResolvedValue({
          success: true,
          message: 'AWS OIDC trust verified successfully',
          accountId: '123456789012',
          roleArn: 'arn:aws:iam::123456789012:role/dcf-gke-role',
        }),
      })

    const wrapper = mount(AwsOidcSetup, {
      props: {
        projectId: 'project-123',
      },
    })

    await wrapper.get('[data-testid="aws-oidc-fetch-step"] button').trigger('click')
    await flushPromises()
    await findButtonByText(wrapper, 'Continue to Verification').trigger('click')
    await wrapper.get('[data-testid="aws-role-arn"]').setValue(
      'arn:aws:iam::123456789012:role/dcf-gke-role',
    )
    await wrapper.get('[data-testid="aws-region"]').setValue('us-east-1')
    await findButtonByText(wrapper, 'Verify Connection').trigger('click')
    await flushPromises()

    expect(globalThis.fetch).toHaveBeenLastCalledWith(
      'https://api.test/api/v1/projects/project-123/integrations/aws/oidc/verify',
      expect.objectContaining({
        method: 'POST',
        headers: expect.objectContaining({
          Authorization: 'Bearer id-token',
          'Content-Type': 'application/json',
          'X-Tenant-ID': 'tenant-enhance',
        }),
        body: JSON.stringify({
          roleArn: 'arn:aws:iam::123456789012:role/dcf-gke-role',
          region: 'us-east-1',
        }),
      }),
    )
    expect(wrapper.emitted('verified')).toBeTruthy()
    expect(wrapper.text()).toContain('AWS OIDC trust verified successfully')
  })

  it('shows verify errors without clearing the entered role and region', async () => {
    globalThis.fetch
      .mockResolvedValueOnce({
        ok: true,
        json: vi.fn().mockResolvedValue({
          success: true,
          setupCommands: {
            steps: [
              {
                step: 1,
                title: 'Create the role',
                description: 'Create your IAM role.',
                commands: ['aws iam create-role'],
              },
            ],
          },
        }),
      })
      .mockResolvedValueOnce({
        ok: false,
        json: vi.fn().mockResolvedValue({
          success: false,
          message: 'No AWS integration found for this project',
        }),
      })

    const wrapper = mount(AwsOidcSetup, {
      props: {
        projectId: 'project-123',
      },
    })

    await wrapper.get('[data-testid="aws-oidc-fetch-step"] button').trigger('click')
    await flushPromises()
    await findButtonByText(wrapper, 'Continue to Verification').trigger('click')
    await wrapper.get('[data-testid="aws-role-arn"]').setValue(
      'arn:aws:iam::123456789012:role/dcf-gke-role',
    )
    await wrapper.get('[data-testid="aws-region"]').setValue('us-east-1')
    await findButtonByText(wrapper, 'Verify Connection').trigger('click')
    await flushPromises()

    expect(wrapper.text()).toContain('No AWS integration found for this project')
    expect(wrapper.get('[data-testid="aws-role-arn"]').element.value).toBe(
      'arn:aws:iam::123456789012:role/dcf-gke-role',
    )
    expect(wrapper.get('[data-testid="aws-region"]').element.value).toBe('us-east-1')
  })
})
