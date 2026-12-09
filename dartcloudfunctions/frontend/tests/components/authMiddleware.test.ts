import { beforeEach, describe, expect, it, vi } from 'vitest'

const navigateToMock = vi.fn((path: string) => path)
let nuxtApp: any
let runtimeConfig: any

vi.mock('nuxt/app', () => ({
  defineNuxtRouteMiddleware: (middleware: any) => middleware,
  navigateTo: navigateToMock,
  useNuxtApp: () => nuxtApp,
  useRuntimeConfig: () => runtimeConfig,
}))

const authMiddleware = (await import('../../middleware/auth.global')).default as (
  to: { path: string; query?: { organization: string } },
) => Promise<string | undefined>

function authWithUser(user: unknown = { uid: 'user-1' }) {
  return {
    onAuthStateChanged(callback: (user: unknown) => void) {
      callback(user)
      return vi.fn()
    },
  }
}

function setHostname(hostname: string) {
  vi.stubGlobal('window', {
    location: { hostname },
  })
}

describe('auth route middleware', () => {
  beforeEach(() => {
    navigateToMock.mockClear()
    localStorage.clear()
    setHostname('app.dartcloudfunctions.com')
    runtimeConfig = {
      public: {
        routeProtectionHosts:
          'app.dartcloudfunctions.com,dartcloudfunctions-prod.web.app,dartcloudfunctions-prod--*.web.app',
      },
    }
    nuxtApp = {
      $firebaseAuth: authWithUser(),
      $api: vi.fn().mockResolvedValue({
        subscription: 'enterprise',
        status: 'active',
      }),
    }
  })

  it('does not enforce subscription routing on localhost', async () => {
    setHostname('localhost')

    await expect(authMiddleware({ path: '/enterprise' })).resolves.toBeUndefined()

    expect(nuxtApp.$api).not.toHaveBeenCalled()
    expect(navigateToMock).not.toHaveBeenCalled()
  })

  it('verifies Suite membership on the native Standard page without legacy billing', async () => {
    const organization = '11111111-1111-4111-8111-111111111111'
    nuxtApp.$suiteFunctions = { configured:true, begin:vi.fn(),load:vi.fn().mockResolvedValue({organizationId:organization}) }
    await expect(authMiddleware({path:'/StandardPage/',query:{organization}})).resolves.toBeUndefined()
    expect(nuxtApp.$suiteFunctions.begin).toHaveBeenCalledWith(organization)
    expect(nuxtApp.$suiteFunctions.load).toHaveBeenCalledOnce()
    expect(nuxtApp.$api).not.toHaveBeenCalled()
  })

  it('returns to Suite sign-in when native-page membership cannot be verified', async () => {
    const organization = '11111111-1111-4111-8111-111111111111'
    nuxtApp.$suiteFunctions = { configured:true, begin:vi.fn(),load:vi.fn().mockRejectedValue({status:403}) }
    await authMiddleware({path:'/StandardPage',query:{organization}})
    expect(navigateToMock).toHaveBeenCalledWith({path:'/suite',query:{organization}})
    expect(nuxtApp.$api).not.toHaveBeenCalled()
  })

  it('enforces subscription routing on configured preview hosts', async () => {
    setHostname('dartcloudfunctions-prod--fix-routing.web.app')
    nuxtApp.$firebaseAuth = authWithUser(null)

    await expect(authMiddleware({ path: '/enterprise' })).resolves.toBe('/login')

    expect(nuxtApp.$api).not.toHaveBeenCalled()
    expect(navigateToMock).toHaveBeenCalledWith('/login')
  })

  it('allows preview routing when runtime config excludes the preview host', async () => {
    setHostname('dartcloudfunctions-prod--fix-routing.web.app')
    runtimeConfig.public.routeProtectionHosts = 'app.dartcloudfunctions.com'

    await expect(authMiddleware({ path: '/enterprise' })).resolves.toBeUndefined()

    expect(nuxtApp.$api).not.toHaveBeenCalled()
    expect(navigateToMock).not.toHaveBeenCalled()
  })

  it('does not call billing for unprotected production routes', async () => {
    await expect(authMiddleware({ path: '/login' })).resolves.toBeUndefined()

    expect(nuxtApp.$api).not.toHaveBeenCalled()
    expect(navigateToMock).not.toHaveBeenCalled()
  })

  it('fails closed on protected routes when Firebase auth is unavailable', async () => {
    nuxtApp.$firebaseAuth = undefined

    await expect(authMiddleware({ path: '/enterprise' })).resolves.toBe('/login')

    expect(nuxtApp.$api).not.toHaveBeenCalled()
    expect(navigateToMock).toHaveBeenCalledWith('/login')
  })

  it('redirects unauthenticated production users from protected routes to login', async () => {
    nuxtApp.$firebaseAuth = authWithUser(null)

    await expect(authMiddleware({ path: '/enterprise' })).resolves.toBe('/login')

    expect(navigateToMock).toHaveBeenCalledWith('/login')
  })

  it('redirects inactive subscriptions to plan selection even when a plan is present', async () => {
    nuxtApp.$api = vi.fn().mockResolvedValue({
      subscription: 'enterprise',
      status: 'canceled',
    })

    await expect(authMiddleware({ path: '/enterprise/settings' })).resolves.toBe('/plan')

    expect(navigateToMock).toHaveBeenCalledWith('/plan')
  })

  it('redirects active users away from dashboards outside their plan', async () => {
    nuxtApp.$api = vi.fn().mockResolvedValue({
      subscription: 'standard',
      status: 'trialing',
    })

    await expect(authMiddleware({ path: '/enterprise/settings' })).resolves.toBe('/StandardPage')

    expect(navigateToMock).toHaveBeenCalledWith('/StandardPage')
  })

  it('accepts subscription status from legacy tenant response fields', async () => {
    nuxtApp.$api = vi.fn().mockResolvedValue({
      subscription: 'enterprise',
      subscriptionStatus: 'active',
    })

    await expect(authMiddleware({ path: '/enterprise/settings' })).resolves.toBeUndefined()

    expect(navigateToMock).not.toHaveBeenCalled()
  })

  it('allows active users to stay within their subscribed dashboard', async () => {
    await expect(authMiddleware({ path: '/enterprise/settings' })).resolves.toBeUndefined()

    expect(navigateToMock).not.toHaveBeenCalled()
  })

  it('uses the cached active subscription snapshot during transient billing failures', async () => {
    localStorage.setItem(
      'backendAuthContext',
      JSON.stringify({
        subscription: {
          plan: 'enterprise',
          status: 'active',
        },
      }),
    )
    nuxtApp.$api = vi.fn().mockRejectedValue(new Error('temporary outage'))

    await expect(authMiddleware({ path: '/enterprise/settings' })).resolves.toBeUndefined()

    expect(navigateToMock).not.toHaveBeenCalled()
  })
})
