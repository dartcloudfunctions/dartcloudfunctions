export type CheckoutPlan = 'standard' | 'enhanced' | 'enterprise'

export type CheckoutPayloadOptions = {
  planId: string
  origin?: string
  referralId?: string
}

export type SubscriptionCheckoutPayload = {
  type: 'subscription'
  planId: CheckoutPlan
  successUrl: string
  cancelUrl: string
  referralId?: string
  promotekit_referral?: string
}

export type BillingSubscriptionPayload = {
  subscription?: string | null
  plan?: string | null
  status?: string | null
  billingCycle?: string | null
  externalId?: string | null
  canceledAt?: string | null
}

export function normalizeCheckoutPlan(planId: string): CheckoutPlan | null {
  const normalized = planId.trim().toLowerCase()
  if (normalized === 'entreprise') return 'enterprise'
  if (normalized === 'standard' || normalized === 'enhanced' || normalized === 'enterprise') {
    return normalized
  }
  return null
}

export function dashboardPathForPlan(planId: string): string {
  const plan = normalizeCheckoutPlan(planId)
  switch (plan) {
    case 'standard':
      return '/StandardPage'
    case 'enhanced':
      return '/enhance'
    case 'enterprise':
      return '/enterprise'
    default:
      return '/plan'
  }
}

export function billingSuccessPath(planId: string): string {
  const plan = normalizeCheckoutPlan(planId)
  const encodedPlan = encodeURIComponent(plan ?? planId)
  return `/billing-success?checkout=success&plan=${encodedPlan}`
}

export function buildSubscriptionCheckoutPayload(
  options: CheckoutPayloadOptions,
): SubscriptionCheckoutPayload {
  const plan = normalizeCheckoutPlan(options.planId)
  if (!plan) {
    throw new Error(`Unsupported checkout plan: ${options.planId}`)
  }

  const origin = options.origin?.replace(/\/+$/, '') ?? ''
  const referralId = options.referralId?.trim()

  return {
    type: 'subscription',
    planId: plan,
    successUrl: `${origin}${billingSuccessPath(plan)}`,
    cancelUrl: `${origin}/plan`,
    ...(referralId
      ? {
          referralId,
          promotekit_referral: referralId,
        }
      : {}),
  }
}

export function extractBillingUrl(response: unknown, key: 'checkoutUrl' | 'portalUrl'): string {
  const payload = response as any
  const candidates = [
    payload?.[key],
    payload?.data?.[key],
    payload?.data?.data?.[key],
    payload?.response?.data?.[key],
    payload?.response?.data?.data?.[key],
  ]

  for (const candidate of candidates) {
    if (typeof candidate === 'string' && candidate.trim()) {
      return candidate
    }
  }

  return ''
}

export function isFreePlanCheckoutResponse(response: unknown): boolean {
  const payload = response as any
  return Boolean(payload?.freePlan || payload?.data?.freePlan || payload?.data?.data?.freePlan)
}

function readJsonFromStorage(key: string): Record<string, any> | null {
  if (!process.client) return null

  try {
    const raw = globalThis.localStorage?.getItem(key)
    return raw ? JSON.parse(raw) : null
  } catch {
    return null
  }
}

export function syncStoredBillingSubscription(data: BillingSubscriptionPayload | null | undefined) {
  if (!process.client || !data) return

  const plan = data.subscription ?? data.plan
  const nextSubscription = {
    ...(readJsonFromStorage('backendAuthContext')?.subscription ?? {}),
    ...(plan ? { plan } : {}),
    ...(data.status ? { status: data.status } : {}),
    ...(data.billingCycle ? { billingCycle: data.billingCycle } : {}),
    ...(data.externalId ? { externalId: data.externalId } : {}),
    ...(data.canceledAt ? { canceledAt: data.canceledAt } : {}),
  }

  for (const key of ['backendAuthContext', 'user_status']) {
    const context = readJsonFromStorage(key)
    if (!context) continue
    globalThis.localStorage?.setItem(
      key,
      JSON.stringify({
        ...context,
        subscription: {
          ...(context.subscription ?? {}),
          ...nextSubscription,
        },
      }),
    )
  }
}
