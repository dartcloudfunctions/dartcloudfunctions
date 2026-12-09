import { computed, onMounted, ref } from 'vue'
import { buildApiV1Url } from '~/utils/api'

const PROVIDER_LABELS: Record<string, string> = {
  password: 'Email and password',
  'google.com': 'Google',
  'github.com': 'GitHub',
  'microsoft.com': 'Microsoft',
}

export function usePasswordProvider() {
  const { $firebaseAuth } = useNuxtApp()
  const accountEmail = ref('')
  const providerIds = ref<string[]>([])
  const loadingProviders = ref(true)

  const hasPasswordProvider = computed(() => providerIds.value.includes('password'))

  const signInProviderLabel = computed(() => {
    const externalProviders = providerIds.value.filter((providerId) => providerId !== 'password')
    const providers = externalProviders.length ? externalProviders : providerIds.value
    const labels = providers.map((providerId) => PROVIDER_LABELS[providerId] || providerId)

    return labels.join(', ') || 'your identity provider'
  })

  const loadSignInProviders = async () => {
    loadingProviders.value = true

    try {
      const auth = $firebaseAuth as any
      await auth?.authStateReady?.()

      const user = auth?.currentUser
      if (!user) return

      await user.reload?.().catch(() => {})

      accountEmail.value =
        user.email ||
        user.providerData?.find((provider: any) => provider?.email)?.email ||
        ''
      providerIds.value =
        user.providerData?.map((provider: any) => provider?.providerId).filter(Boolean) || []
    } finally {
      loadingProviders.value = false
    }
  }

  const sendPasswordSetupEmail = async () => {
    if (!accountEmail.value) {
      throw new Error('No account email is available for this user.')
    }

    const response = await fetch(buildApiV1Url('/auth/forgot-password'), {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ email: accountEmail.value }),
    })

    if (!response.ok) {
      const body = await response.json().catch(() => null)
      throw new Error(body?.error || body?.message || 'Unable to send password setup email.')
    }
  }

  onMounted(loadSignInProviders)

  return {
    accountEmail,
    hasPasswordProvider,
    loadSignInProviders,
    loadingProviders,
    sendPasswordSetupEmail,
    signInProviderLabel,
  }
}
