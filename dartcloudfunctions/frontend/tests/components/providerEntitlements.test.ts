import { beforeEach, describe, expect, test } from 'vitest'
import {
  allowedProvidersForPlan,
  comingSoonProvidersForPlan,
  currentSubscriptionPlan,
  filterAllowedProviders,
  isProviderAllowedForPlan,
  isProviderComingSoonForPlan,
  normalizeSubscriptionPlan,
} from '~/utils/providerEntitlements'

describe('provider entitlements', () => {
  beforeEach(() => {
    localStorage.clear()
  })

  test('maps provider access by subscription plan', () => {
    expect(allowedProvidersForPlan('sandbox')).toEqual([])
    expect(allowedProvidersForPlan('standard')).toEqual(['gcp'])
    expect(allowedProvidersForPlan('enhanced')).toEqual(['gcp', 'aws', 'azure'])
    expect(allowedProvidersForPlan('enterprise')).toEqual(['gcp', 'aws', 'azure'])
    expect(allowedProvidersForPlan('unknown')).toEqual([])
  })

  test('does not mark AWS as coming soon for multi-cloud plans', () => {
    expect(comingSoonProvidersForPlan('standard')).toEqual([])
    expect(comingSoonProvidersForPlan('enhanced')).toEqual([])
    expect(comingSoonProvidersForPlan('enterprise')).toEqual([])
    expect(isProviderComingSoonForPlan('AWS', 'enhanced')).toBe(false)
    expect(isProviderComingSoonForPlan('Azure', 'enhanced')).toBe(false)
  })

  test('allows only GCP on standard', () => {
    expect(isProviderAllowedForPlan('GCP', 'standard')).toBe(true)
    expect(isProviderAllowedForPlan('aws', 'standard')).toBe(false)
    expect(isProviderAllowedForPlan('Azure', 'standard')).toBe(false)
  })

  test('resolves the current plan from backend auth context storage', () => {
    localStorage.setItem(
      'backendAuthContext',
      JSON.stringify({ subscription: { plan: 'enhanced' } }),
    )

    expect(currentSubscriptionPlan()).toBe('enhanced')
    expect(filterAllowedProviders(['GCP', 'AWS', 'Azure'])).toEqual(['gcp', 'aws', 'azure'])
  })

  test('prefers the selected tenant membership subscription over the canonical tenant plan', () => {
    localStorage.setItem('activeTenantId', 'tenant-enhance')
    localStorage.setItem(
      'backendAuthContext',
      JSON.stringify({ subscription: { plan: 'sandbox' } }),
    )
    localStorage.setItem(
      'tenantMemberships',
      JSON.stringify([
        {
          id: 'tenant-sandbox',
          tenant_name: 'Sandbox Workspace',
          subscription: { plan: 'sandbox', status: 'active' },
        },
        {
          id: 'tenant-enhance',
          tenant_name: 'Enhance Workspace',
          subscription: { plan: 'enhanced', status: 'active' },
        },
      ]),
    )

    expect(currentSubscriptionPlan()).toBe('enhanced')
    expect(filterAllowedProviders(['GCP', 'AWS', 'Azure'])).toEqual(['gcp', 'aws', 'azure'])
  })

  test('normalizes missing or unsupported plans to none', () => {
    expect(normalizeSubscriptionPlan('')).toBe('none')
    expect(currentSubscriptionPlan()).toBe('none')
    expect(filterAllowedProviders(['gcp', 'aws', 'azure'])).toEqual([])
  })
})
