import { computed, onMounted, reactive, ref } from 'vue'
import { useNuxtApp } from '#app'
import {
  EmailAuthProvider,
  reauthenticateWithCredential,
  reauthenticateWithPopup,
  sendEmailVerification,
} from 'firebase/auth'
import { useMfa } from '~/composables/useMfa'

const RECAPTCHA_CONTAINER_ID = 'password-mfa-recaptcha'
const COUNTRY_OPTIONS = [
  { code: 'US', label: 'United States (+1)', dialCode: '+1', placeholder: '(978) 585-6936' },
  { code: 'CA', label: 'Canada (+1)', dialCode: '+1', placeholder: '(416) 555-0123' },
  { code: 'GB', label: 'United Kingdom (+44)', dialCode: '+44', placeholder: '07700 900123' },
  { code: 'IN', label: 'India (+91)', dialCode: '+91', placeholder: '98765 43210' },
  { code: 'AU', label: 'Australia (+61)', dialCode: '+61', placeholder: '0412 345 678' },
]

function normalizeMessage(error: any, fallback: string) {
  const code = error?.code || ''
  if (code === 'auth/invalid-verification-code' || code === 'auth/code-expired') {
    return 'Invalid or expired verification code.'
  }
  if (code === 'auth/missing-email') {
    return 'This Firebase account does not have an email address. Please sign in with an email/password account or add an email first.'
  }
  if (code === 'auth/missing-phone-number') {
    return 'Please enter a valid phone number.'
  }
  if (code === 'auth/missing-verification-code') {
    return 'Please enter the verification code.'
  }
  return error?.message || fallback
}

export function usePasswordTwoFactor() {
  const { $firebaseAuth } = useNuxtApp()
  const { $googleProvider, $githubProvider, $microsoftProvider } = useNuxtApp()
  const auth = $firebaseAuth
  const mfa = useMfa(auth)

  const loading = ref(false)
  const errorMessage = ref('')
  const infoMessage = ref('')
  const setupMessage = ref('')
  const emailVerified = ref(false)
  const accountEmail = ref('')
  const phoneNumber = ref('')
  const selectedCountryCode = ref('US')
  const verificationCode = ref('')
  const factors = ref<any[]>([])
  const enrollment = reactive({
    verificationId: '',
    phoneNumber: '',
    issuer: '',
    method: '',
    hintText: '',
  })

  const primaryFactor = computed(() => factors.value[0] || null)
  const isEnabled = computed(() => factors.value.length > 0)
  const hasEnrollmentData = computed(() => Boolean(enrollment.verificationId))
  const isBusy = computed(() => loading.value)
  const selectedCountry = computed(
    () => COUNTRY_OPTIONS.find(option => option.code === selectedCountryCode.value) || COUNTRY_OPTIONS[0],
  )
  const phonePlaceholder = computed(() => selectedCountry.value.placeholder)

  function normalizePhoneNumber(rawPhoneNumber: string) {
    const rawValue = rawPhoneNumber.trim()
    if (!rawValue) {
      return ''
    }

    if (rawValue.startsWith('+')) {
      const normalized = `+${rawValue.slice(1).replace(/\D/g, '')}`
      return normalized.length > 1 ? normalized : ''
    }

    if (rawValue.startsWith('00')) {
      const normalized = `+${rawValue.slice(2).replace(/\D/g, '')}`
      return normalized.length > 1 ? normalized : ''
    }

    const digits = rawValue.replace(/\D/g, '')
    if (!digits) {
      return ''
    }

    const country = selectedCountry.value
    if (country.dialCode === '+1') {
      if (digits.length === 10) {
        return `+1${digits}`
      }
      if (digits.length === 11 && digits.startsWith('1')) {
        return `+${digits}`
      }
    }

    return `${country.dialCode}${digits}`
  }

  async function waitForAuthReady() {
    if (!auth) {
      return null
    }

    if (typeof auth.authStateReady === 'function') {
      await auth.authStateReady()
    }

    return auth.currentUser || null
  }

  function clearMessages() {
    errorMessage.value = ''
    infoMessage.value = ''
    setupMessage.value = ''
  }

  function resetEnrollment() {
    enrollment.verificationId = ''
    enrollment.phoneNumber = ''
    enrollment.issuer = ''
    enrollment.method = ''
    enrollment.hintText = ''
    verificationCode.value = ''
  }

  function syncEnrollment(next: Partial<typeof enrollment> | null) {
    resetEnrollment()
    if (next) {
      Object.assign(enrollment, next)
    }
  }

  function getPrimaryProviderId(user: any) {
    const providerIds = (user?.providerData || [])
      .map((provider: any) => provider?.providerId)
      .filter(Boolean)

    return providerIds.find((providerId: string) => providerId !== 'password') || 'password'
  }

  async function reauthenticateUser(user: any) {
    const providerId = getPrimaryProviderId(user)

    if (providerId === 'password') {
      const email =
        user.email ||
        user.providerData?.find((provider: any) => provider?.email)?.email ||
        ''

      if (!email) {
        throw new Error('This account is missing an email address for reauthentication.')
      }

      const currentPassword = globalThis.prompt(
        'For security, enter your current password to continue with SMS 2-step verification.',
      )

      if (!currentPassword) {
        throw new Error('Reauthentication cancelled.')
      }

      const credential = EmailAuthProvider.credential(email, currentPassword)
      await reauthenticateWithCredential(user, credential)
      return
    }

    if (providerId === 'google.com') {
      await reauthenticateWithPopup(user, $googleProvider)
      return
    }

    if (providerId === 'github.com') {
      await reauthenticateWithPopup(user, $githubProvider)
      return
    }

    if (providerId === 'microsoft.com') {
      await reauthenticateWithPopup(user, $microsoftProvider)
      return
    }

    throw new Error(`Unsupported reauthentication provider: ${providerId}`)
  }

  async function runWithRecentLogin(user: any, action: () => Promise<void>) {
    try {
      await action()
    } catch (error: any) {
      if (error?.code !== 'auth/requires-recent-login') {
        throw error
      }

      await reauthenticateUser(user)
      await action()
    }
  }

  async function loadStatus() {
    clearMessages()
    loading.value = true

    try {
      const user = await waitForAuthReady()
      if (!user) {
        factors.value = []
        emailVerified.value = false
        accountEmail.value = ''
        infoMessage.value = 'Sign in to manage SMS 2-step verification.'
        return
      }

      await user.reload().catch(() => {})
      accountEmail.value =
        user.email ||
        user.providerData?.find((provider: any) => provider?.email)?.email ||
        ''
      emailVerified.value = Boolean(user.emailVerified)
      factors.value = mfa.listSmsFactors(user)
      if (factors.value.length > 0) {
        infoMessage.value = `${factors.value.length} SMS verification factor(s) are active.`
        phoneNumber.value = primaryFactor.value?.phoneNumber || phoneNumber.value
      } else {
        infoMessage.value = 'No SMS 2-step verification factor is active yet.'
      }
    } catch (error: any) {
      errorMessage.value = normalizeMessage(
        error,
        'Unable to load SMS 2-step verification status.',
      )
    } finally {
      loading.value = false
    }
  }

  async function startEnrollment() {
    clearMessages()

    const user = await waitForAuthReady()
    if (!user) {
      errorMessage.value = 'Please sign in again to enable SMS 2-step verification.'
      return
    }

    await user.reload().catch(() => {})
    if (!user.emailVerified) {
      errorMessage.value = 'Please verify your email before enabling SMS 2-step verification.'
      return
    }

    if (!phoneNumber.value.trim()) {
      errorMessage.value = 'Please enter a phone number.'
      return
    }

    const normalizedPhoneNumber = normalizePhoneNumber(phoneNumber.value)
    if (!normalizedPhoneNumber) {
      errorMessage.value = 'Please enter a valid phone number.'
      return
    }

    loading.value = true
    try {
      let challenge: any = null
      await runWithRecentLogin(user, async () => {
        challenge = await mfa.startSmsEnrollment(
          user,
          normalizedPhoneNumber,
          RECAPTCHA_CONTAINER_ID,
        )
      })

      syncEnrollment(challenge)
      setupMessage.value = challenge.hintText
      phoneNumber.value = normalizedPhoneNumber
      infoMessage.value = `A verification code was sent to ${normalizedPhoneNumber}.`
    } catch (error: any) {
      errorMessage.value = normalizeMessage(
        error,
        'Unable to start SMS verification setup.',
      )
    } finally {
      loading.value = false
    }
  }

  async function verifyEnrollment() {
    clearMessages()

    const user = await waitForAuthReady()
    if (!user) {
      errorMessage.value = 'Please sign in again to verify SMS 2-step verification.'
      return
    }

    if (!enrollment.verificationId) {
      errorMessage.value = 'Start SMS setup first.'
      return
    }

    if (!verificationCode.value.trim()) {
      errorMessage.value = 'Enter the verification code sent to your phone.'
      return
    }

    loading.value = true
    try {
      await runWithRecentLogin(user, async () => {
        await mfa.completeSmsEnrollment(
          user,
          enrollment.verificationId,
          verificationCode.value.trim(),
          phoneNumber.value.trim() || enrollment.phoneNumber || 'SMS verification',
        )
      })
      await loadStatus()
      setupMessage.value = 'SMS 2-step verification enabled.'
      resetEnrollment()
    } catch (error: any) {
      errorMessage.value = normalizeMessage(
        error,
        'Unable to verify the SMS code.',
      )
    } finally {
      loading.value = false
    }
  }

  async function removeFactor(factorUid: string) {
    const user = await waitForAuthReady()
    if (!user) {
      errorMessage.value = 'Please sign in again to remove SMS 2-step verification.'
      return
    }

    loading.value = true
    clearMessages()
    try {
      await runWithRecentLogin(user, async () => {
        await mfa.unenrollSmsFactor(user, factorUid)
      })
      await loadStatus()
      infoMessage.value = 'SMS verification factor removed.'
    } catch (error: any) {
      errorMessage.value = normalizeMessage(
        error,
        'Unable to remove the SMS verification factor.',
      )
    } finally {
      loading.value = false
    }
  }

  async function disableAllFactors() {
    const user = await waitForAuthReady()
    if (!user) {
      errorMessage.value = 'Please sign in again to disable SMS 2-step verification.'
      return
    }

    loading.value = true
    clearMessages()
    try {
      let removedCount = 0
      await runWithRecentLogin(user, async () => {
        removedCount = await mfa.disableAllSmsFactors(user)
      })
      await loadStatus()
      infoMessage.value = removedCount
        ? 'SMS 2-step verification disabled.'
        : 'No SMS verification factors were active.'
    } catch (error: any) {
      errorMessage.value = normalizeMessage(
        error,
        'Unable to disable SMS 2-step verification.',
      )
    } finally {
      loading.value = false
    }
  }

  async function handleToggleMfa() {
    if (loading.value) return
    if (isEnabled.value) {
      await disableAllFactors()
      return
    }

    if (hasEnrollmentData.value) {
      setupMessage.value = 'Enter the code you received on your phone to finish setup.'
      return
    }

    if (!emailVerified.value) {
      setupMessage.value = 'Verify your email first, then you can enable SMS 2-step verification.'
      return
    }

    setupMessage.value = 'Enter your phone number and send a code to start setup.'
  }

  async function cancelEnrollment() {
    resetEnrollment()
    setupMessage.value = 'SMS 2-step verification setup cancelled.'
    await loadStatus()
  }

  async function sendVerificationEmail() {
    const user = await waitForAuthReady()
    if (!user) {
      errorMessage.value = 'Please sign in again to send a verification email.'
      return
    }

    loading.value = true
    clearMessages()
    try {
      await user.reload().catch(() => {})
      const email =
        user.email ||
        user.providerData?.find((provider: any) => provider?.email)?.email ||
        ''
      if (!email) {
        errorMessage.value =
          'This Firebase account does not have an email address. Please sign in with an email/password account or add an email first.'
        return
      }
      await sendEmailVerification(user)
      infoMessage.value = 'Verification email sent. Please check your inbox.'
    } catch (error: any) {
      errorMessage.value = normalizeMessage(
        error,
        'Unable to send verification email.',
      )
    } finally {
      loading.value = false
    }
  }

  onMounted(() => {
    void loadStatus()
  })

  return {
    loading,
    errorMessage,
    infoMessage,
    setupMessage,
    factors,
    enrollment,
    verificationCode,
    phoneNumber,
    selectedCountryCode,
    countryOptions: COUNTRY_OPTIONS,
    phonePlaceholder,
    isBusy,
    hasEnrollmentData,
    isEnabled,
    emailVerified,
    accountEmail,
    primaryFactor,
    loadStatus,
    startEnrollment,
    verifyEnrollment,
    removeFactor,
    disableAllFactors,
    handleToggleMfa,
    cancelEnrollment,
    sendVerificationEmail,
    recaptchaContainerId: RECAPTCHA_CONTAINER_ID,
  }
}
