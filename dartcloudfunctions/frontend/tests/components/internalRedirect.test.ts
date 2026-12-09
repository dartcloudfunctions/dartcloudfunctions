import { afterEach, describe, expect, it } from 'vitest'
import {
  DEFAULT_AUTH_REDIRECT,
  isProductionRouteProtectionHost,
  isRouteProtectionHost,
  isProtectedPlanRoute,
  resolveInternalRedirectTarget,
  resolvePlanRouteAccess,
  resolvePostLoginFallback,
} from '~/utils/internalRedirect'

describe('internalRedirect', () => {
  afterEach(() => {
    localStorage.clear()
  })

  it('routes active enterprise subscriptions to the enterprise app', () => {
    localStorage.setItem(
      'backendAuthContext',
      JSON.stringify({
        subscription: {
          plan: 'enterprise',
          status: 'active',
        },
      }),
    )

    expect(resolvePostLoginFallback()).toBe('/enterprise')
  })

  it('falls back to the sandbox app when sandbox mode was started without a subscription', () => {
    localStorage.setItem('sandbox_started', 'true')

    expect(resolvePostLoginFallback()).toBe('/sandbox')
  })

  it('ignores unsafe redirect targets and falls back to the configured default', () => {
    expect(resolveInternalRedirectTarget('https://evil.example')).toBe(DEFAULT_AUTH_REDIRECT)
    expect(resolveInternalRedirectTarget('//evil.example')).toBe(DEFAULT_AUTH_REDIRECT)
    expect(resolveInternalRedirectTarget('/enterprise')).toBe('/enterprise')
  })

  it('matches route protection hosts from exact and wildcard runtime config', () => {
    const hosts = 'app.dartcloudfunctions.com,dartcloudfunctions-prod--*.web.app'

    expect(isRouteProtectionHost('app.dartcloudfunctions.com', hosts)).toBe(true)
    expect(isRouteProtectionHost('dartcloudfunctions-prod--feature.web.app', hosts)).toBe(true)
    expect(isRouteProtectionHost('localhost', hosts)).toBe(false)
  })

  it('keeps the legacy production-host helper on the same matching path', () => {
    expect(isProductionRouteProtectionHost('app.dartcloudfunctions.com')).toBe(true)
    expect(isProductionRouteProtectionHost('dartcloudfunctions-prod--feature.web.app')).toBe(true)
    expect(isProductionRouteProtectionHost('localhost')).toBe(false)
  })

  it('detects exact and nested plan routes', () => {
    expect(isProtectedPlanRoute('/enterprise')).toBe(true)
    expect(isProtectedPlanRoute('/enterprise/settings')).toBe(true)
    expect(isProtectedPlanRoute('/enhance/admin/logs')).toBe(true)
    expect(isProtectedPlanRoute('/StandardPage/users')).toBe(true)
    expect(isProtectedPlanRoute('/plan')).toBe(false)
  })

  it('redirects unauthorized nested plan routes to the active subscription dashboard', () => {
    localStorage.setItem(
      'backendAuthContext',
      JSON.stringify({
        subscription: {
          plan: 'standard',
          status: 'trialing',
        },
      }),
    )

    expect(resolvePlanRouteAccess('/StandardPage/users')).toEqual({
      protected: true,
      redirect: null,
    })
    expect(resolvePlanRouteAccess('/enterprise/settings')).toEqual({
      protected: true,
      redirect: '/StandardPage',
    })
  })

  it('keeps sandbox users in the sandbox app and sends users without access to plan selection', () => {
    localStorage.setItem('sandbox_started', 'true')

    expect(resolvePlanRouteAccess('/enhance/settings')).toEqual({
      protected: true,
      redirect: '/sandbox',
    })

    localStorage.clear()

    expect(resolvePlanRouteAccess('/enterprise')).toEqual({
      protected: true,
      redirect: DEFAULT_AUTH_REDIRECT,
    })
  })
})
