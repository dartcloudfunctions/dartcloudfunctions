<script setup lang="ts">
import { computed, onMounted, ref } from 'vue'
import { toast } from 'vue3-toastify'
import { useCheckout } from '~/composables/useCheckout'
import { extractBillingUrl, syncStoredBillingSubscription } from '~/utils/billingCheckout'

type BillingSubscription = {
  subscription?: string | null
  status?: string | null
  billingCycle?: string | null
  externalId?: string | null
}

type PlanKey = 'sandbox' | 'standard' | 'enhanced' | 'enterprise' | 'none'

const { $api } = useNuxtApp() as any
const { startCheckout } = useCheckout()
const {
  access: aiAccess,
  isDisabledByRollout: aiAccessDisabledByRollout,
  isEnabled: aiAccessEnabled,
  isVisible: aiAccessVisible,
  loadAccess: loadAiAccess,
  loading: aiAccessLoading,
  openActivation: openAiActivation,
} = useDartCodeAiAccess()

const loading = ref(true)
const portalLoading = ref(false)
const checkoutPlan = ref('')
const subscription = ref<BillingSubscription>({
  subscription: 'none',
  status: 'inactive',
  billingCycle: 'annual',
})

const plans = [
  {
    key: 'standard',
    name: 'Standard',
    price: '$24',
    cadence: 'per year',
    description: 'Single-cloud production deployments for small teams.',
    features: [
      'Unlimited projects',
      'Unlimited functions',
      'Managed Dart deployments',
      'GCP deployment target',
      'Deployment logs',
    ],
  },
  {
    key: 'enhanced',
    name: 'Enhanced',
    price: '$288',
    cadence: 'per year',
    description: 'GCP, AWS, and Azure targets, analytics, and team workflows.',
    badge: 'Most Popular',
    features: [
      'Everything in Standard',
      'GCP, AWS, and Azure targets',
      'Deployment and status summaries',
      'AWS Lambda deployments',
      'Analytics access',
      'Team member workflows',
      'Deployment logs',
      'Priority product support',
    ],
  },
  {
    key: 'enterprise',
    name: 'Enterprise',
    price: 'Custom',
    cadence: 'contact sales',
    description: 'Custom support, governance, and deployment terms.',
    features: [
      'Everything in Enhanced',
      'Custom user and team terms',
      'Contract-led compliance planning',
      'Premium integrations',
      'Enterprise GKE runtime target',
    ],
  },
] as const

const normalizePlan = (value?: string | null): PlanKey => {
  const normalized = value?.toLowerCase().trim()
  if (
    normalized === 'sandbox' ||
    normalized === 'standard' ||
    normalized === 'enhanced' ||
    normalized === 'enterprise'
  ) {
    return normalized
  }
  return 'none'
}

const localStatus = () => {
  if (!process.client) return null
  const raw = localStorage.getItem('user_status') || localStorage.getItem('backendAuthContext')
  if (!raw) return null

  try {
    return JSON.parse(raw)
  } catch {
    return null
  }
}

const loadSubscription = async () => {
  loading.value = true
  try {
    const response = await $api('/billing/subscription', { method: 'GET' })
    const data = response?.data?.data ?? response?.data ?? response
    subscription.value = {
      subscription: data?.subscription ?? data?.plan ?? 'none',
      status: data?.status ?? 'inactive',
      billingCycle: data?.billingCycle ?? 'annual',
      externalId: data?.externalId ?? null,
    }
    syncStoredBillingSubscription(subscription.value)
  } catch (error) {
    console.warn('Unable to load billing subscription, using local status:', error)
    const fallback = localStatus()
    subscription.value = {
      subscription:
        fallback?.subscription?.plan ??
        fallback?.plan ??
        fallback?.subscriptionPlan ??
        (fallback?.isSandbox ? 'sandbox' : 'none'),
      status:
        fallback?.subscription?.status ??
        fallback?.subscriptionStatus ??
        (fallback?.isSandbox ? 'active' : 'inactive'),
      billingCycle: fallback?.subscription?.billingCycle ?? 'annual',
      externalId: fallback?.subscription?.externalId ?? null,
    }
  } finally {
    loading.value = false
  }
}

const currentPlan = computed<PlanKey>(() => normalizePlan(subscription.value.subscription))
const currentStatus = computed(() => (subscription.value.status ?? 'inactive').toLowerCase())
const isSandbox = computed(() => currentPlan.value === 'sandbox')
const isActive = computed(() => currentStatus.value === 'active' || currentStatus.value === 'trialing')
const currentPlanLabel = computed(() => {
  if (currentPlan.value === 'none') return 'No active plan'
  return `${currentPlan.value.charAt(0).toUpperCase()}${currentPlan.value.slice(1)}`
})

const planRank: Record<PlanKey, number> = {
  none: 0,
  sandbox: 0,
  standard: 1,
  enhanced: 2,
  enterprise: 3,
}

const primaryActionLabel = (plan: (typeof plans)[number]) => {
  if (plan.key === currentPlan.value && isActive.value) return 'Current Plan'
  if (plan.key === 'enterprise') return 'Contact Sales'
  if (isActive.value && planRank[plan.key] < planRank[currentPlan.value]) {
    return 'Downgrade Plan'
  }
  return isSandbox.value ? 'Upgrade to Keep Data' : 'Upgrade Plan'
}

const selectPlan = async (plan: (typeof plans)[number]) => {
  if (plan.key === currentPlan.value && isActive.value) return
  checkoutPlan.value = plan.key
  try {
    await startCheckout(plan.key)
  } finally {
    checkoutPlan.value = ''
  }
}

const openPortal = async () => {
  portalLoading.value = true
  try {
    const response = await $api('/billing/portal', {
      method: 'POST',
      data: {
        returnUrl: process.client ? window.location.href : '/plan',
      },
    })
    const portalUrl = extractBillingUrl(response, 'portalUrl')
    if (portalUrl && process.client) {
      window.location.href = portalUrl
      return
    }
    toast.error('Billing portal did not return a URL.')
  } catch (error: any) {
    console.error('Unable to open billing portal:', error)
    toast.error(
      error?.response?.data?.error?.message ||
        'Unable to open billing portal for this workspace.',
    )
  } finally {
    portalLoading.value = false
  }
}

onMounted(async () => {
  await loadSubscription()
  await loadAiAccess()
})

const aiAccessStatusLabel = computed(() => {
  if (aiAccessLoading.value) return 'Checking AI access...'
  if (aiAccessDisabledByRollout.value) return 'AI is not enabled for this workspace yet.'
  if (aiAccessEnabled.value) return 'AI is enabled for this workspace.'
  if (aiAccess.value?.aiFeatureAccess?.hasCompedAccess) {
    return 'AI access is enabled by workspace policy.'
  }
  return 'Enterprise AI access is available through DartCodeAI licensing.'
})

const aiAccessActionLabel = computed(() => {
  if (aiAccessLoading.value) return 'Checking...'
  if (aiAccessDisabledByRollout.value) return 'Unavailable'
  if (aiAccessEnabled.value) return 'Manage AI Access'
  return 'Activate AI'
})
</script>

<template>
  <section class="w-full space-y-6">
    <div class="flex flex-col gap-4 border-b border-gray-200 pb-5 md:flex-row md:items-start md:justify-between">
      <div>
        <div class="flex items-center gap-3">
          <img src="/icons/wallet-2.svg" alt="" class="h-7 w-7" />
          <h2 class="text-xl font-semibold text-gray-900">Plans</h2>
        </div>
        <p class="mt-2 text-sm text-gray-500">
          Upgrade and manage billing through Stripe checkout.
        </p>
      </div>

      <button
        type="button"
        :disabled="portalLoading || isSandbox || !isActive"
        class="rounded-md bg-[#42489E] px-4 py-2 text-sm font-medium text-white disabled:cursor-not-allowed disabled:bg-gray-300"
        @click="openPortal"
      >
        {{ portalLoading ? 'Opening...' : 'Manage Plan' }}
      </button>
    </div>

    <div class="rounded-md border border-[#42489E] bg-[#F4F5FF] p-4">
      <div class="flex flex-col gap-3 md:flex-row md:items-center md:justify-between">
        <div>
          <p class="text-sm font-medium text-gray-500">Current Plan</p>
          <p class="text-lg font-semibold text-gray-900">
            {{ loading ? 'Loading...' : currentPlanLabel }}
          </p>
          <p class="text-sm text-gray-500">
            Status: {{ loading ? 'checking' : currentStatus }}
          </p>
        </div>
        <div v-if="isSandbox" class="rounded-md border border-amber-200 bg-amber-50 px-3 py-2 text-sm text-amber-900">
          Upgrade before sandbox cleanup to retain tenant data.
        </div>
      </div>
    </div>

    <div class="rounded-md border border-gray-200 p-4 text-sm text-gray-600">
      Customer promotion codes are entered directly in Stripe checkout.
    </div>

    <div
      v-if="aiAccessVisible"
      class="rounded-md border border-gray-200 bg-white p-4"
    >
      <div class="flex flex-col gap-4 md:flex-row md:items-center md:justify-between">
        <div>
          <h3 class="text-lg font-semibold text-gray-900">AI Access</h3>
          <p class="mt-1 text-sm text-gray-500">
            {{ aiAccessStatusLabel }}
          </p>
        </div>
        <button
          type="button"
          :disabled="aiAccessLoading || aiAccessDisabledByRollout"
          class="rounded-md bg-[#42489E] px-4 py-2 text-sm font-medium text-white disabled:cursor-not-allowed disabled:bg-gray-300"
          @click="openAiActivation"
        >
          {{ aiAccessActionLabel }}
        </button>
      </div>
    </div>

    <div class="grid gap-4 xl:grid-cols-3">
      <article
        v-for="plan in plans"
        :key="plan.key"
        class="flex min-h-[420px] flex-col rounded-md border border-gray-200 bg-white p-5 shadow-sm"
        :class="plan.key === currentPlan && isActive ? 'border-[#42489E] bg-[#FAFAFF]' : ''"
      >
        <div class="flex items-start justify-between gap-3">
          <div>
            <h3 class="text-lg font-semibold text-gray-900">{{ plan.name }}</h3>
            <p class="mt-1 text-sm text-gray-500">{{ plan.description }}</p>
          </div>
          <span
            v-if="plan.badge"
            class="rounded-md bg-black px-2 py-1 text-xs font-medium text-white"
          >
            {{ plan.badge }}
          </span>
        </div>

        <div class="mt-5">
          <span class="text-3xl font-semibold text-gray-900">{{ plan.price }}</span>
          <span class="ml-1 text-sm text-gray-500">{{ plan.cadence }}</span>
        </div>

        <ul class="mt-5 flex-1 space-y-3 text-sm text-gray-600">
          <li v-for="feature in plan.features" :key="feature" class="flex items-start gap-2">
            <span class="mt-0.5 text-[#42489E]">+</span>
            <span>{{ feature }}</span>
          </li>
        </ul>

        <button
          type="button"
          :disabled="checkoutPlan === plan.key || (plan.key === currentPlan && isActive)"
          class="mt-6 w-full rounded-md bg-[#42489E] px-4 py-2 text-sm font-medium text-white disabled:cursor-not-allowed disabled:bg-gray-300"
          @click="selectPlan(plan)"
        >
          {{ checkoutPlan === plan.key ? 'Starting...' : primaryActionLabel(plan) }}
        </button>
      </article>
    </div>
  </section>
</template>
