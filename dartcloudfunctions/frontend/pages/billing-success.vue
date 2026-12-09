<script setup lang="ts">
import { computed, onMounted, ref } from 'vue'
import {
  dashboardPathForPlan,
  normalizeCheckoutPlan,
  syncStoredBillingSubscription,
} from '~/utils/billingCheckout'

const router = useRouter()
const route = useRoute()
const { $api } = useNuxtApp() as any

const loading = ref(true)
const statusMessage = ref('Checking your subscription status.')
const refreshFailed = ref(false)

const requestedPlan = computed(() => normalizeCheckoutPlan(route.query.plan?.toString() ?? '') ?? 'standard')

async function refreshSubscription() {
  loading.value = true
  refreshFailed.value = false

  for (let attempt = 0; attempt < 5; attempt += 1) {
    try {
      const response = await $api('/billing/subscription', { method: 'GET' })
      const data = response?.data?.data ?? response?.data ?? response
      const plan = normalizeCheckoutPlan(data?.subscription ?? data?.plan ?? requestedPlan.value)
      const status = data?.status?.toString().toLowerCase()

      if (plan && (status === 'active' || status === 'trialing')) {
        syncStoredBillingSubscription(data)
        statusMessage.value = 'Subscription active. Redirecting...'
        await router.replace(dashboardPathForPlan(plan))
        return
      }

      statusMessage.value = 'Stripe checkout completed. Waiting for subscription confirmation.'
    } catch (error) {
      console.warn('Subscription refresh failed:', error)
      statusMessage.value = 'Still waiting for the subscription update.'
    }

    await new Promise((resolve) => setTimeout(resolve, 1200))
  }

  refreshFailed.value = true
  loading.value = false
}

onMounted(refreshSubscription)
</script>

<template>
  <main class="flex min-h-screen items-center justify-center bg-gray-100 p-6">
    <section class="w-full max-w-md rounded-md bg-white p-6 text-center shadow-lg">
      <img src="/icons/DCFlogo.png" alt="DartCloudFunctions" class="mx-auto mb-5 h-12 object-contain" />
      <h1 class="text-xl font-semibold text-gray-900">Finalizing Billing</h1>
      <p class="mt-2 text-sm text-gray-600">{{ statusMessage }}</p>

      <div v-if="loading" class="mx-auto mt-6 h-8 w-8 animate-spin rounded-full border-4 border-gray-200 border-t-[#42489E]" />

      <div v-else-if="refreshFailed" class="mt-6 space-y-3">
        <button
          type="button"
          class="w-full rounded-md bg-[#42489E] px-4 py-2 text-sm font-medium text-white"
          @click="refreshSubscription"
        >
          Refresh Status
        </button>
        <button
          type="button"
          class="w-full rounded-md border border-[#42489E] px-4 py-2 text-sm font-medium text-[#42489E]"
          @click="router.replace(dashboardPathForPlan(requestedPlan))"
        >
          Continue to Dashboard
        </button>
      </div>
    </section>
  </main>
</template>
