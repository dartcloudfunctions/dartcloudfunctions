import { beforeEach, describe, expect, it, vi } from 'vitest'
import { useBucketIntegration } from '~/composables/useBucketIntegration'

vi.mock('~/composables/useApiBaseUrl', () => ({
  useApiBaseUrl: () => 'https://api.test',
}))

describe('useBucketIntegration', () => {
  beforeEach(() => {
    vi.clearAllMocks()
    localStorage.clear()
    localStorage.setItem('idToken', 'id-token')
    vi.stubGlobal(
      'fetch',
      vi.fn().mockResolvedValue({
        ok: true,
        json: vi.fn().mockResolvedValue({
          success: true,
          check: {
            exists: true,
            accessible: true,
          },
        }),
      }),
    )
  })

  it('uses the canonical AWS bucket validate and save endpoints', async () => {
    const bucket = useBucketIntegration()
    bucket.bucketName.value = 'dcf-aws-bucket'

    await bucket.checkBucket('project-123', 'aws', {
      codebuildProject: 'dcf-lambda-build',
      ecrRepositoryUri:
        '123456789012.dkr.ecr.us-east-1.amazonaws.com/dcf-lambda-repo',
      lambdaExecutionRoleArn:
        'arn:aws:iam::123456789012:role/lambda-execution-role',
    })

    expect(globalThis.fetch).toHaveBeenLastCalledWith(
      'https://api.test/api/v1/projects/project-123/integrations/aws/bucket/validate',
      expect.objectContaining({
        method: 'POST',
        body: JSON.stringify({
          bucketName: 'dcf-aws-bucket',
          codebuildProject: 'dcf-lambda-build',
          ecrRepositoryUri:
            '123456789012.dkr.ecr.us-east-1.amazonaws.com/dcf-lambda-repo',
          lambdaExecutionRoleArn:
            'arn:aws:iam::123456789012:role/lambda-execution-role',
        }),
      }),
    )
    expect(bucket.isValid.value).toBe(true)

    globalThis.fetch.mockResolvedValueOnce({
      ok: true,
      json: vi.fn().mockResolvedValue({
        success: true,
        message: 'Bucket configuration saved',
      }),
    })

    await expect(
      bucket.saveBucket('project-123', 'aws', {
        codebuildProject: 'dcf-lambda-build',
        ecrRepositoryUri:
          '123456789012.dkr.ecr.us-east-1.amazonaws.com/dcf-lambda-repo',
        lambdaExecutionRoleArn:
          'arn:aws:iam::123456789012:role/lambda-execution-role',
      }),
    ).resolves.toBe(true)

    expect(globalThis.fetch).toHaveBeenLastCalledWith(
      'https://api.test/api/v1/projects/project-123/integrations/aws/bucket/save',
      expect.objectContaining({
        method: 'POST',
        body: JSON.stringify({
          bucketName: 'dcf-aws-bucket',
          codebuildProject: 'dcf-lambda-build',
          ecrRepositoryUri:
            '123456789012.dkr.ecr.us-east-1.amazonaws.com/dcf-lambda-repo',
          lambdaExecutionRoleArn:
            'arn:aws:iam::123456789012:role/lambda-execution-role',
        }),
      }),
    )
  })

  it('keeps the existing GCP bucket check and config endpoints', async () => {
    const bucket = useBucketIntegration()
    bucket.bucketName.value = 'dcf-gcp-bucket'

    await bucket.checkBucket('project-123', 'gcp')

    expect(globalThis.fetch).toHaveBeenLastCalledWith(
      'https://api.test/api/v1/projects/project-123/integrations/gcp/bucket/check?bucketName=dcf-gcp-bucket',
      expect.objectContaining({
        method: 'GET',
      }),
    )

    globalThis.fetch.mockResolvedValueOnce({
      ok: true,
      json: vi.fn().mockResolvedValue({
        success: true,
        message: 'Bucket configuration saved',
      }),
    })

    await expect(bucket.saveBucket('project-123', 'gcp')).resolves.toBe(true)

    expect(globalThis.fetch).toHaveBeenLastCalledWith(
      'https://api.test/api/v1/projects/project-123/integrations/gcp/bucket/config',
      expect.objectContaining({
        method: 'POST',
      }),
    )
  })
})
