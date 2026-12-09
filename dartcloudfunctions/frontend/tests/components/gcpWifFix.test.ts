import { describe, expect, it } from 'vitest'
import {
  buildDefaultGcpWifFix,
  resolveGcpRuntimeSubject,
} from '~/utils/gcpWifFix'

describe('GCP WIF runtime identity guidance', () => {
  it('uses the dedicated development Kubernetes subject', () => {
    expect(resolveGcpRuntimeSubject('https://dev-api.example.test')).toBe(
      'system:serviceaccount:dartcloudfunctions-dev:flux-system-dartcloudfunctions-dev',
    )
  })

  it('uses the dedicated production Kubernetes subject', () => {
    const apiBaseUrl = 'https://api.example.test'

    expect(resolveGcpRuntimeSubject(apiBaseUrl)).toBe(
      'system:serviceaccount:dartcloudfunctions-prod:flux-system-dartcloudfunctions-prod',
    )

    const fix = buildDefaultGcpWifFix({
      apiBaseUrl,
      serviceAccountEmail:
        'dcf-prod-1@customer-project.iam.gserviceaccount.com',
      projectNumber: '123456789012',
      pool: 'dcf-gke-pool',
    })

    expect(fix.member).toContain(
      '/subject/system:serviceaccount:dartcloudfunctions-prod:flux-system-dartcloudfunctions-prod',
    )
    expect(fix.command).not.toContain('devops-poc')
  })
})
