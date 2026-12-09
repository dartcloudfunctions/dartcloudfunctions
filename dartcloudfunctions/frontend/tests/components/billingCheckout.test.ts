import { beforeEach, describe, expect, test } from 'vitest'
import {
  billingSuccessPath,
  buildSubscriptionCheckoutPayload,
  dashboardPathForPlan,
  extractBillingUrl,
  isFreePlanCheckoutResponse,
  normalizeCheckoutPlan,
  syncStoredBillingSubscription,
} from '~/utils/billingCheckout'

describe('billing checkout utilities', () => {
  beforeEach(() => {
    ;(process as any).client = true
    localStorage.clear()
  })

  test('normalizes supported checkout plans', () => {
    expect(normalizeCheckoutPlan('standard')).toBe('standard')
    expect(normalizeCheckoutPlan('Enhanced')).toBe('enhanced')
    expect(normalizeCheckoutPlan('entreprise')).toBe('enterprise')
    expect(normalizeCheckoutPlan('sandbox')).toBeNull()
  })

  test('builds DCF checkout payload with referral metadata', () => {
    expect(
      buildSubscriptionCheckoutPayload({
        planId: 'standard',
        origin: 'https://app.dartcloudfunctions.com/',
        referralId: 'ref_123',
      }),
    ).toEqual({
      type: 'subscription',
      planId: 'standard',
      successUrl:
        'https://app.dartcloudfunctions.com/billing-success?checkout=success&plan=standard',
      cancelUrl: 'https://app.dartcloudfunctions.com/plan',
      referralId: 'ref_123',
      promotekit_referral: 'ref_123',
    })
  })

  test('extracts wrapped billing URLs from axios and response-wrapper shapes', () => {
    expect(extractBillingUrl({ data: { data: { checkoutUrl: 'https://stripe.test' } } }, 'checkoutUrl')).toBe(
      'https://stripe.test',
    )
    expect(extractBillingUrl({ data: { portalUrl: 'https://portal.test' } }, 'portalUrl')).toBe(
      'https://portal.test',
    )
  })

  test('maps post-checkout dashboard paths', () => {
    expect(billingSuccessPath('enhanced')).toBe('/billing-success?checkout=success&plan=enhanced')
    expect(dashboardPathForPlan('standard')).toBe('/StandardPage')
    expect(dashboardPathForPlan('enhanced')).toBe('/enhance')
  })

  test('detects sandbox/free checkout activation responses', () => {
    expect(isFreePlanCheckoutResponse({ data: { data: { freePlan: true } } })).toBe(true)
    expect(isFreePlanCheckoutResponse({ data: { data: { checkoutUrl: 'x' } } })).toBe(false)
  })

  test('syncs verified subscription details into stored auth context', () => {
    localStorage.setItem(
      'backendAuthContext',
      JSON.stringify({
        subscription: {
          plan: 'standard',
          status: 'active',
          billingCycle: 'annual',
          externalId: 'sub_old',
        },
      }),
    )

    syncStoredBillingSubscription({
      subscription: 'enhanced',
      status: 'active',
      billingCycle: 'annual',
      externalId: 'sub_new',
    })

    expect(JSON.parse(localStorage.getItem('backendAuthContext') || '{}').subscription).toEqual({
      plan: 'enhanced',
      status: 'active',
      billingCycle: 'annual',
      externalId: 'sub_new',
    })
  })
})
