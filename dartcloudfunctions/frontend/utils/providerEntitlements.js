const PLAN_ALLOWED_PROVIDERS = {
  sandbox: [],
  standard: ['gcp'],
  enhanced: ['gcp', 'aws', 'azure'],
  enterprise: ['gcp', 'aws', 'azure'],
}

const PLAN_COMING_SOON_PROVIDERS = {
  sandbox: [],
  standard: [],
  enhanced: [],
  enterprise: [],
}

const PROVIDER_LABELS = {
  gcp: 'GCP',
  aws: 'AWS',
  azure: 'Azure',
}

export const normalizeSubscriptionPlan = (value = '') => {
  const plan = value?.toString().trim().toLowerCase()
  return Object.prototype.hasOwnProperty.call(PLAN_ALLOWED_PROVIDERS, plan) ? plan : 'none'
}

export const normalizeProvider = (value = '') => {
  const provider = value?.toString().trim().toLowerCase()
  return Object.prototype.hasOwnProperty.call(PROVIDER_LABELS, provider) ? provider : ''
}

export const providerLabel = (value = '') => {
  const provider = normalizeProvider(value)
  return provider ? PROVIDER_LABELS[provider] : value?.toString() || ''
}

export const allowedProvidersForPlan = (planType = '') => {
  const plan = normalizeSubscriptionPlan(planType)
  return [...(PLAN_ALLOWED_PROVIDERS[plan] || [])]
}

export const comingSoonProvidersForPlan = (planType = '') => {
  const plan = normalizeSubscriptionPlan(planType)
  return [...(PLAN_COMING_SOON_PROVIDERS[plan] || [])]
}

export const isProviderAllowedForPlan = (provider, planType = '') => {
  const normalizedProvider = normalizeProvider(provider)
  if (!normalizedProvider) return false
  return allowedProvidersForPlan(planType).includes(normalizedProvider)
}

export const isProviderComingSoonForPlan = (provider, planType = '') => {
  const normalizedProvider = normalizeProvider(provider)
  if (!normalizedProvider) return false
  return comingSoonProvidersForPlan(planType).includes(normalizedProvider)
}

export const canUseGkeRuntimeForPlan = (planType = '') => {
  return normalizeSubscriptionPlan(planType) === 'enterprise'
}

const readJsonFromStorage = (key) => {
  try {
    const raw = globalThis.localStorage?.getItem(key)
    return raw ? JSON.parse(raw) : null
  } catch {
    return null
  }
}

const subscriptionPlanFrom = (value) => {
  if (!value) return ''
  if (typeof value === 'string') return value
  if (typeof value !== 'object') return ''
  return (
    value.plan ||
    value.subscription ||
    value.subscriptionPlan ||
    value.tier ||
    ''
  )
}

const selectedTenantSubscription = (authContext) => {
  const activeTenantId =
    globalThis.localStorage?.getItem('activeTenantId')?.trim() ||
    authContext?.active_tenant_id?.toString().trim() ||
    authContext?.activeTenantId?.toString().trim() ||
    ''
  const memberships =
    readJsonFromStorage('tenantMemberships') ||
    authContext?.tenants ||
    []

  if (activeTenantId && Array.isArray(memberships)) {
    const selectedMembership = memberships.find((membership) => {
      const membershipId =
        membership?.id ||
        membership?.tenant_id ||
        membership?.organization_id ||
        membership?.raw?.tenant_id ||
        ''
      return membershipId?.toString() === activeTenantId
    })

    if (selectedMembership) {
      return (
        selectedMembership.subscription ||
        selectedMembership.tenant_subscription ||
        selectedMembership.active_tenant_subscription ||
        selectedMembership.raw?.subscription ||
        selectedMembership.plan ||
        null
      )
    }
  }

  return authContext?.active_tenant_subscription || null
}

export const currentSubscriptionPlan = () => {
  const authContext = readJsonFromStorage('backendAuthContext')
  return normalizeSubscriptionPlan(
    subscriptionPlanFrom(selectedTenantSubscription(authContext)) ||
      subscriptionPlanFrom(authContext?.subscription) ||
      subscriptionPlanFrom(authContext?.plan),
  )
}

export const isProviderAllowedForCurrentPlan = (provider) => {
  return isProviderAllowedForPlan(provider, currentSubscriptionPlan())
}

export const isProviderComingSoonForCurrentPlan = (provider) => {
  return isProviderComingSoonForPlan(provider, currentSubscriptionPlan())
}

export const canUseGkeRuntimeForCurrentPlan = () => {
  return canUseGkeRuntimeForPlan(currentSubscriptionPlan())
}

export const filterAllowedProviders = (providers = [], planType = currentSubscriptionPlan()) => {
  const seen = new Set()
  return providers
    .map((provider) => normalizeProvider(provider))
    .filter((provider) => {
      if (!provider || seen.has(provider)) return false
      seen.add(provider)
      return isProviderAllowedForPlan(provider, planType)
    })
}
