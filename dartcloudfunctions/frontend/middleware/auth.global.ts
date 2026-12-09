import {
  defineNuxtRouteMiddleware,
  navigateTo,
  useNuxtApp,
  useRuntimeConfig,
} from 'nuxt/app'
import { suiteUuid } from '~/utils/suiteWorkspace'
import {
  PLAN_ROUTE_MAP,
  isProtectedPlanRoute,
  isRouteProtectionHost,
  protectedPlanForPath,
  resolvePlanRouteAccess,
} from '~/utils/internalRedirect'

type PlanKey = 'none' | 'sandbox' | 'standard' | 'enhanced' | 'enterprise'

const ACTIVE_SUBSCRIPTION_STATUSES = new Set(['active', 'trialing'])

function normalizePlan(raw: unknown): PlanKey {
  const candidate = typeof raw === 'object' && raw !== null && 'plan' in raw
    ? (raw as { plan?: unknown }).plan
    : raw

  const plan = String(candidate ?? '')
    .trim()
    .toLowerCase()

  if (plan === 'sandbox' || plan === 'standard' || plan === 'enhanced' || plan === 'enterprise') {
    return plan
  }

  return 'none'
}

function normalizeStatus(raw: unknown): string {
  return String(raw ?? '')
    .trim()
    .toLowerCase()
}

function dashboardPathForPlan(plan: PlanKey): string {
  return plan === 'none' ? '/plan' : PLAN_ROUTE_MAP[plan] ?? '/plan'
}

export default defineNuxtRouteMiddleware(async (to) => {
  if (process.server) return

  if (to.path.toLowerCase().replace(/\/$/, '') === '/standardpage' && to.query?.organization !== undefined) {
    const organization = to.query.organization
    if (typeof organization !== 'string' || !suiteUuid.test(organization))
      return navigateTo('/suite')
    const suite = (useNuxtApp() as any).$suiteFunctions
    if (!suite?.configured) return navigateTo({ path: '/suite', query: { organization } })
    try {
      suite.begin(organization)
      await suite.load()
      return
    } catch {
      return navigateTo({ path: '/suite', query: { organization } })
    }
  }

  if (!isProtectedPlanRoute(to.path)) return

  const routeProtectionHosts = useRuntimeConfig().public.routeProtectionHosts
  if (!isRouteProtectionHost(window.location.hostname, routeProtectionHosts)) {
    return
  }

  const { $firebaseAuth, $api } = useNuxtApp() as any

  if (!$firebaseAuth?.onAuthStateChanged) {
    return navigateTo('/login')
  }

  // Wait for Firebase auth restoration
  const user = await new Promise<any>((resolve) => {
    let unsubscribe: (() => void) | undefined
    unsubscribe = $firebaseAuth.onAuthStateChanged((user: any) => {
      Promise.resolve().then(() => unsubscribe?.())
      resolve(user)
    })
  })

  if (!user) {
    return navigateTo('/login')
  }

  if (!$api) {
    return navigateTo(resolvePlanRouteAccess(to.path).redirect ?? '/plan')
  }

  try {
    // Fetch active subscription
    const response = await $api('/billing/subscription', {
      method: 'GET',
    })

    const data = response?.data?.data ?? response?.data ?? response

    const plan = normalizePlan(data?.subscription ?? data?.plan)
    const status = normalizeStatus(
      data?.status ?? data?.subscription?.status ?? data?.subscriptionStatus,
    )

    if (plan === 'none' || !ACTIVE_SUBSCRIPTION_STATUSES.has(status)) {
      return navigateTo('/plan')
    }

    const requiredPlan = protectedPlanForPath(to.path)

    if (requiredPlan && plan !== requiredPlan) {
      return navigateTo(dashboardPathForPlan(plan))
    }
  } catch {
    const cachedAccess = resolvePlanRouteAccess(to.path)
    if (cachedAccess.redirect) {
      return navigateTo(cachedAccess.redirect)
    }
  }
})
