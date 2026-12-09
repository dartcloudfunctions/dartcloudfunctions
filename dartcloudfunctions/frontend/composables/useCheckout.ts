import { useNuxtApp } from 'nuxt/app'
import { toast } from 'vue3-toastify'
import { ensureUuid, waitForReferral } from '~/utils/useReferral'
import {
  buildSubscriptionCheckoutPayload,
  dashboardPathForPlan,
  extractBillingUrl,
  isFreePlanCheckoutResponse,
  normalizeCheckoutPlan,
} from '~/utils/billingCheckout'

export function useCheckout() {
  const startCheckout = async (planId: string) => {
    try {
      const { $api } = useNuxtApp() as any
      const normalizedPlanId = normalizeCheckoutPlan(planId)

      if (!normalizedPlanId) {
        toast.error('Unsupported plan selected.')
        return
      }

      if (normalizedPlanId === 'enterprise') {
        if (process.client) {
          window.location.href = '/plan'
        }
        return
      }

      ensureUuid()
      const referral = await waitForReferral()
      const payload = buildSubscriptionCheckoutPayload({
        planId: normalizedPlanId,
        origin: process.client ? window.location.origin : '',
        referralId: referral,
      })

      const res = await $api('/billing/checkout', {
        method: 'POST',
        data: payload,
      })

      if (isFreePlanCheckoutResponse(res) && process.client) {
        window.location.href = dashboardPathForPlan(normalizedPlanId)
        return
      }

      const checkoutUrl = extractBillingUrl(res, 'checkoutUrl')
      if (checkoutUrl && process.client) {
        window.location.href = checkoutUrl
        return
      }

      console.warn('No checkout URL returned in response')
      toast.error('Unable to start checkout. Please try again.')
    } catch (e) {
      console.error('Error starting checkout:', e)
      toast.error('Unable to start checkout. Please try again.')
    }
  }

  return { startCheckout }
}
