const DEFAULT_AUTH_REDIRECT = '/plan'

const PLAN_ROUTE_MAP = {
  sandbox: '/sandbox',
  standard: '/StandardPage',
  enhanced: '/enhance',
  enterprise: '/enterprise',
}

const PRODUCTION_ROUTE_PROTECTION_HOST = 'app.dartcloudfunctions.com'
const DEFAULT_ROUTE_PROTECTION_HOSTS = [
  PRODUCTION_ROUTE_PROTECTION_HOST,
  'dartcloudfunctions-prod.web.app',
  'dartcloudfunctions-prod--*.web.app',
]

const ACTIVE_SUBSCRIPTION_STATUSES = new Set(['active', 'trialing'])

function normalizePath(path = '') {
  return (path.toString().split(/[?#]/)[0].replace(/\/+$/, '') || '/')
}

function isRouteWithinBase(path, basePath) {
  const normalizedPath = normalizePath(path).toLowerCase()
  const normalizedBase = normalizePath(basePath).toLowerCase()
  return normalizedPath === normalizedBase || normalizedPath.startsWith(`${normalizedBase}/`)
}

function readJsonFromStorage(key) {
  try {
    const raw = globalThis.localStorage?.getItem(key)
    return raw ? JSON.parse(raw) : null
  } catch {
    return null
  }
}

function normalizeSubscriptionPlan(subscription) {
  const plan = subscription?.plan?.toString().trim().toLowerCase()
  return plan && PLAN_ROUTE_MAP[plan] ? plan : null
}

function hasActiveSubscription(subscription) {
  const status = subscription?.status?.toString().trim().toLowerCase()
  return ACTIVE_SUBSCRIPTION_STATUSES.has(status)
}

function hasStartedSandbox() {
  return globalThis.localStorage?.getItem('sandbox_started') === 'true'
}

function normalizeHostValue(value) {
  return value?.toString().trim().toLowerCase().replace(/^https?:\/\//, '').split('/')[0] ?? ''
}

function routeProtectionHostPatterns(rawHosts) {
  if (Array.isArray(rawHosts)) {
    return rawHosts.map(normalizeHostValue).filter(Boolean)
  }

  if (typeof rawHosts === 'string') {
    const hosts = rawHosts
      .split(',')
      .map(normalizeHostValue)
      .filter(Boolean)

    return hosts.length > 0 ? hosts : DEFAULT_ROUTE_PROTECTION_HOSTS
  }

  return DEFAULT_ROUTE_PROTECTION_HOSTS
}

function matchesHostPattern(hostname, pattern) {
  if (!hostname || !pattern) {
    return false
  }

  if (pattern === '*') {
    return true
  }

  if (!pattern.includes('*')) {
    return hostname === pattern
  }

  const regex = new RegExp(`^${pattern
    .split('*')
    .map((part) => part.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'))
    .join('.*')}$`)
  return regex.test(hostname)
}

export function isRouteProtectionHost(
  hostname = globalThis.location?.hostname,
  configuredHosts,
) {
  const normalizedHostname = normalizeHostValue(hostname)
  return routeProtectionHostPatterns(configuredHosts).some((pattern) => (
    matchesHostPattern(normalizedHostname, pattern)
  ))
}

export function isProductionRouteProtectionHost(
  hostname = globalThis.location?.hostname,
  configuredHosts,
) {
  return isRouteProtectionHost(hostname, configuredHosts)
}

export function protectedPlanForPath(path) {
  const entry = Object.entries(PLAN_ROUTE_MAP).find(([, basePath]) => (
    isRouteWithinBase(path, basePath)
  ))
  return entry?.[0] ?? null
}

export function isProtectedPlanRoute(path) {
  return protectedPlanForPath(path) !== null
}

export function resolveAuthorizedDashboardPath() {
  const authContext = readJsonFromStorage('backendAuthContext')
  const subscription = authContext?.subscription

  if (hasActiveSubscription(subscription)) {
    const plan = normalizeSubscriptionPlan(subscription)
    if (plan) {
      return PLAN_ROUTE_MAP[plan]
    }
  }

  if (hasStartedSandbox()) {
    return PLAN_ROUTE_MAP.sandbox
  }

  return DEFAULT_AUTH_REDIRECT
}

export function resolvePlanRouteAccess(path) {
  const requestedPlan = protectedPlanForPath(path)
  if (!requestedPlan) {
    return { protected: false, redirect: null }
  }

  const authorizedPath = resolveAuthorizedDashboardPath()

  if (authorizedPath === DEFAULT_AUTH_REDIRECT) {
    return { protected: true, redirect: DEFAULT_AUTH_REDIRECT }
  }

  if (isRouteWithinBase(path, authorizedPath)) {
    return { protected: true, redirect: null }
  }

  return { protected: true, redirect: authorizedPath }
}

export function resolvePostLoginFallback() {
  return resolveAuthorizedDashboardPath()
}

export function resolveInternalRedirectTarget(rawRedirect, fallback = DEFAULT_AUTH_REDIRECT) {
  const value = Array.isArray(rawRedirect) ? rawRedirect[0] : rawRedirect

  if (typeof value !== 'string') {
    return fallback
  }

  const trimmed = value.trim()
  if (!trimmed.startsWith('/') || trimmed.startsWith('//')) {
    return fallback
  }

  return trimmed
}

export {
  DEFAULT_AUTH_REDIRECT,
  DEFAULT_ROUTE_PROTECTION_HOSTS,
  PLAN_ROUTE_MAP,
  PRODUCTION_ROUTE_PROTECTION_HOST,
}
