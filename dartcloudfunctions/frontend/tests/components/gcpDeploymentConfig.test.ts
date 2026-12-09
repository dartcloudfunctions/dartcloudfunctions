import { describe, expect, test } from 'vitest'
import {
  buildGcpDeploymentTarget,
  isCompleteGcpDeploymentConfig,
  normalizeGcpDeploymentConfig,
} from '~/utils/gcpDeploymentConfig'

describe('GCP deployment config', () => {
  test('normalizes persisted bucket config into deployment config', () => {
    const config = normalizeGcpDeploymentConfig({
      configured: true,
      bucketName: 'dcf-gcs-bucket',
      region: 'us-central1',
      artifactRepository: 'customer-repo',
      runtimeTarget: 'cloud_run',
    })

    expect(config).toEqual({
      configured: true,
      bucketName: 'dcf-gcs-bucket',
      containerName: 'dcf-gcs-bucket',
      region: 'us-central1',
      artifactRepository: 'customer-repo',
      runtimeTarget: 'cloud_run',
      serviceName: '',
      namespace: 'default',
    })
    expect(isCompleteGcpDeploymentConfig(config)).toBe(true)
  })

  test('treats configured Cloud Run config as complete without a fixed service name', () => {
    expect(
      isCompleteGcpDeploymentConfig({
        bucketName: 'dcf-gcs-bucket',
        region: 'us-central1',
        artifactRepository: 'customer-repo',
        runtimeTarget: 'cloud_run',
        serviceName: '',
        namespace: 'default',
      }),
    ).toBe(true)
  })

  test('does not treat missing runtime target as complete', () => {
    const config = normalizeGcpDeploymentConfig({
      configured: true,
      bucketName: 'dcf-gcs-bucket',
      region: 'us-central1',
      artifactRepository: 'customer-repo',
    })

    expect(config.runtimeTarget).toBe('')
    expect(isCompleteGcpDeploymentConfig(config)).toBe(false)
  })

  test('preserves stale GKE config and marks it incomplete unless GKE is allowed', () => {
    const staleConfig = normalizeGcpDeploymentConfig({
        configured: true,
        bucketName: 'dcf-gcs-bucket',
        region: 'us-central1',
        artifactRepository: 'customer-repo',
        runtimeTarget: 'gke',
        namespace: 'default',
      })

    expect(staleConfig.runtimeTarget).toBe('gke')
    expect(isCompleteGcpDeploymentConfig(staleConfig)).toBe(false)

    expect(
      isCompleteGcpDeploymentConfig(staleConfig, { allowGke: true }),
    ).toBe(true)
  })

  test('builds Cloud Run deployment target without hardcoded artifact repository fallback', () => {
    expect(
      buildGcpDeploymentTarget(
        {
          bucketName: 'dcf-gcs-bucket',
          region: 'us-central1',
          artifactRepository: 'customer-repo',
          runtimeTarget: 'cloud_run',
          serviceName: 'dartcloudfunctions-test',
        },
        'fn-123',
      ),
    ).toEqual({
      runtimeTarget: 'cloud_run',
      region: 'us-central1',
      artifactRepository: 'customer-repo',
      serviceName: 'dartcloudfunctions-test',
    })
  })

  test('does not build a Cloud Run target from stale GKE config by default', () => {
    expect(
      () => buildGcpDeploymentTarget(
        {
          bucketName: 'dcf-gcs-bucket',
          region: 'us-central1',
          artifactRepository: 'customer-repo',
          runtimeTarget: 'gke',
          namespace: 'default',
        },
        'fn-123',
      ),
    ).toThrow('not allowed')
  })

  test('builds explicit GKE deployment target for enterprise runtime config', () => {
    expect(
      buildGcpDeploymentTarget(
        {
          bucketName: 'dcf-gcs-bucket',
          region: 'us-central1',
          artifactRepository: 'customer-repo',
          runtimeTarget: 'gke',
          namespace: 'customer-runtime',
        },
        'fn-123',
        { allowGke: true },
      ),
    ).toEqual({
      runtimeTarget: 'gke',
      region: 'us-central1',
      artifactRepository: 'customer-repo',
      serviceName: 'dcf-fn-123',
      namespace: 'customer-runtime',
      deploymentName: 'dcf-fn-123',
      containerName: 'dcf-gcs-bucket',
    })
  })

  test('detects incomplete config before deployment', () => {
    expect(
      isCompleteGcpDeploymentConfig({
        bucketName: 'dcf-gcs-bucket',
        region: 'us-central1',
        artifactRepository: '',
        runtimeTarget: 'cloud_run',
        serviceName: 'dartcloudfunctions-test',
        namespace: 'default',
      }),
    ).toBe(false)
  })
})
