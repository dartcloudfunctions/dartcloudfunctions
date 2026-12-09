import { getAuth } from 'firebase/auth'
import { computed, ref } from 'vue'

type AiFeatureAccess = {
  visible?: boolean
  enabled?: boolean
  hasCompedAccess?: boolean
  hasGatewayAccess?: boolean
  accessSource?: string
}

type DartCodeAiAccessSnapshot = {
  productKey?: string
  hasGatewayAccess?: boolean
  hasEnterprisePlus?: boolean
  aiFeatureAccess?: AiFeatureAccess
}

const PRODUCT_KEY = 'dartcloudfunctions'

const trimTrailingSlash = (value?: string) =>
  value?.trim().replace(/\/+$/, '') || ''

export function useDartCodeAiAccess() {
  const runtimeConfig = useRuntimeConfig()
  const access = ref<DartCodeAiAccessSnapshot | null>(null)
  const loading = ref(false)
  const error = ref<unknown>(null)

  const appBaseUrl = computed(() =>
    trimTrailingSlash(runtimeConfig.public.dartCodeAiAppUrl as string) ||
    'https://app.dartcodeai.com',
  )
  const apiBaseUrl = computed(() =>
    trimTrailingSlash(runtimeConfig.public.dartCodeAiApiBaseUrl as string),
  )
  const activationUrl = computed(
    () => `${appBaseUrl.value}/plan?productKey=${PRODUCT_KEY}&plan=enterprise`,
  )
  const aiFeatureAccess = computed(() => access.value?.aiFeatureAccess)
  const isVisible = computed(() => aiFeatureAccess.value?.visible !== false)
  const isEnabled = computed(
    () =>
      access.value?.hasGatewayAccess === true &&
      aiFeatureAccess.value?.enabled !== false,
  )
  const isDisabledByRollout = computed(
    () => isVisible.value && aiFeatureAccess.value?.enabled === false,
  )

  const loadAccess = async () => {
    if (!apiBaseUrl.value) {
      return
    }

    loading.value = true
    error.value = null

    try {
      const token = await getAuth().currentUser?.getIdToken().catch(() => null)
      access.value = await $fetch<DartCodeAiAccessSnapshot>(
        `${apiBaseUrl.value}/api/v1/billing/access`,
        {
          query: { productKey: PRODUCT_KEY },
          headers: token ? { Authorization: `Bearer ${token}` } : {},
          credentials: 'include',
        },
      )
    } catch (err) {
      error.value = err
      access.value = null
    } finally {
      loading.value = false
    }
  }

  const openActivation = () => {
    if (process.client) {
      window.location.href = activationUrl.value
    }
  }

  return {
    access,
    activationUrl,
    error,
    isDisabledByRollout,
    isEnabled,
    isVisible,
    loadAccess,
    loading,
    openActivation,
  }
}
