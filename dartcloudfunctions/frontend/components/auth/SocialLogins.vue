<script setup>
import { computed, ref } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { useNuxtApp } from '#app'
import { linkWithCredential, sendEmailVerification, signInWithPopup, signOut } from 'firebase/auth'
import { getDeviceHeaders } from '~/utils/deviceInfo'
import { resolveInternalRedirectTarget, resolvePostLoginFallback } from '~/utils/internalRedirect'
import { getPreferredTenantId } from '~/utils/tenantAuthContext'
import {
  buildProviderLinkIntent,
  createPasswordCredential,
  matchesLinkIntentEmail,
  normalizeAuthEmail,
  providerLabel,
} from '~/utils/authLinking'
import { shouldRequireEmailVerification } from '~/utils/authVerification'
import { useAuthApiBaseUrl } from '~/composables/useApiBaseUrl'
import { showToast } from '~/utils/toast'

const props = defineProps({
  pendingLink: {
    type: Object,
    default: null,
  },
})

const emit = defineEmits([
  'success',
  'error',
  'mfa-required',
  'link-required',
  'link-completed',
  'clear-link',
])

const loading = ref(false)
const errorMsg = ref('')

const {
  $firebaseAuth: auth,
  $googleProvider,
  $githubProvider,
  $microsoftProvider,
} = useNuxtApp()
const route = useRoute()
const router = useRouter()
const API_BASE = useAuthApiBaseUrl()
const postAuthRedirect = computed(() =>
  resolveInternalRedirectTarget(route.query.redirect, resolvePostLoginFallback()),
)

const isInviteAcceptRedirect = target =>
  typeof target === 'string' && target.startsWith('/accept-invite')

async function post(endpoint, data, token) {
  const response = await globalThis.fetch(`${API_BASE}${endpoint}`, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
      ...getDeviceHeaders(),
    },
    body: JSON.stringify(data),
  })

  let payload = null
  try {
    payload = await response.json()
  } catch {
    payload = null
  }

  if (!response.ok) {
    const error = new Error(
      payload?.details || payload?.error || `Request failed with status ${response.status}`,
    )
    error.code = payload?.code
    error.status = response.status
    error.payload = payload
    throw error
  }

  return payload
}
//
function storeUserSession(user, idToken) {
  globalThis.localStorage?.setItem('idToken', idToken)
  globalThis.localStorage?.setItem('userEmail', user.email || '')
  globalThis.localStorage?.setItem('userName', user.displayName || '')
  globalThis.localStorage?.setItem('userUID', user.uid || '')
}

function storeBackendAuthContext(payload) {
  const data = payload?.data
  if (!data || !globalThis.localStorage) {
    return
  }

  const setJson = (key, value) => {
    globalThis.localStorage?.setItem(key, JSON.stringify(value ?? null))
  }
  const memberships = Array.isArray(data.tenants) ? data.tenants : []
  const fallbackTenant = memberships[0] || {}
  const organizationName =
    data.active_tenant_name ||
    data.organization_name ||
    data.tenant_name ||
    fallbackTenant.organization_name ||
    fallbackTenant.tenant_name ||
    fallbackTenant.name ||
    ''

  globalThis.localStorage.setItem(
    'activeTenantId',
    data.active_tenant_id || data.user?.tenant_id || '',
  )
  globalThis.localStorage.setItem(
    'activeTenantRole',
    data.active_tenant_role || '',
  )
  globalThis.localStorage.setItem(
    'canonicalTenantId',
    data.canonical_tenant_id || data.user?.tenant_id || '',
  )
  globalThis.localStorage.setItem(
    'canonicalRole',
    data.canonical_role || data.user?.role || '',
  )
  globalThis.localStorage.setItem('current_organization', organizationName)
  globalThis.localStorage.setItem('organization_name', organizationName)
  setJson('tenantMemberships', memberships)
  setJson('backendAuthContext', data)
}

async function applyPendingLinkIfNeeded(user) {
  const intent = props.pendingLink
  if (!intent) {
    return null
  }

  const userEmail = normalizeAuthEmail(user.email || intent.email)
  if (!matchesLinkIntentEmail(intent, userEmail)) {
    return null
  }

  let credential = null
  let linkedProviderLabel = null

  if (intent.type === 'provider-credential') {
    credential = intent.pendingCredential
    linkedProviderLabel = intent.attemptedProviderLabel
  } else if (intent.type === 'password-credential') {
    credential = createPasswordCredential(intent)
    linkedProviderLabel = providerLabel('password')
  }

  if (!credential) {
    return null
  }

  try {
    await linkWithCredential(user, credential)
  } catch (err) {
    if (err.code !== 'auth/provider-already-linked') {
      throw err
    }
  }

  emit('link-completed', {
    email: intent.email,
    linkedProviderLabel,
    type: intent.type,
  })
  emit('clear-link')
  return linkedProviderLabel
}

async function handleSocialSignIn(providerId, providerInstance, endpoint) {
  errorMsg.value = ''
  loading.value = true

  try {
    if (!auth || !providerInstance) {
      throw new Error('Authentication is unavailable right now. Please refresh and try again.')
    }

    const result = await signInWithPopup(auth, providerInstance)
    const linkedProviderLabel = await applyPendingLinkIfNeeded(result.user)
    const idToken = await result.user.getIdToken()

    const payload = await post(
      linkedProviderLabel ? '/login' : endpoint,
      {
        idToken,
        tenant_id: getPreferredTenantId(),
      },
      idToken,
    )
    storeUserSession(result.user, idToken)
    storeBackendAuthContext(payload)

    emit('success', {
      provider: providerId,
      linkedProviderLabel,
    })
    router.push(postAuthRedirect.value)
  } catch (err) {
    if (err.code === 'auth/multi-factor-auth-required') {
      emit('mfa-required', err)
      return
    }

    if (err.code === 'auth/account-exists-with-different-credential') {
      const linkIntent = await buildProviderLinkIntent(auth, err, providerId)
      if (linkIntent != null) {
        errorMsg.value = ''
        emit('link-required', linkIntent)
        return
      }
    }

    if (err.code === 'ACCOUNT_INACTIVE') {
      if (isInviteAcceptRedirect(postAuthRedirect.value)) {
        const currentUser = auth.currentUser
        if (currentUser != null) {
          const idToken = await currentUser.getIdToken().catch(() => null)
          if (idToken) {
            storeUserSession(currentUser, idToken)
          }
        }

        showToast.success('Signed in. Complete the invite acceptance to reactivate this account.')
        router.push(postAuthRedirect.value)
        return
      }

      await signOut(auth).catch(() => {})
      globalThis.localStorage?.clear()
    }

    errorMsg.value = `${providerLabel(providerId)} sign-in failed: ${err.message}`
    emit('error', err)
  } finally {
    loading.value = false
  }
}

async function handleGoogleSignIn() {
  await handleSocialSignIn('google.com', $googleProvider, '/signin/google')
}

async function handleGithubSignIn() {
  await handleSocialSignIn('github.com', $githubProvider, '/signin/github')
}

async function handleMicrosoftSignIn() {
  await handleSocialSignIn('microsoft.com', $microsoftProvider, '/signin/microsoft')
}
</script>

<template>
  <div class="flex flex-col gap-3 w-full mt-6">
    <div class="w-[90%] mx-auto border-b border-[#B7B8B9] my-6"></div>
    <button
      @click="handleGoogleSignIn"
      :disabled="loading"
      class="w-full border border-[#c9c9ca] shadow-md py-3 rounded-lg flex items-center justify-center gap-2 disabled:opacity-50"
    >
      <img src="../../public/icons/google.svg" width="29" /><span>Google</span>
    </button>

    <button
      @click="handleGithubSignIn"
      :disabled="loading"
      class="w-full border border-[#c9c9ca] shadow-md py-3 rounded-lg flex items-center justify-center gap-2 disabled:opacity-50"
    >
      <img src="../../public/icons/github.svg" width="28" /><span>GitHub</span>
    </button>

    <button
      @click="handleMicrosoftSignIn"
      :disabled="loading"
      class="w-full border border-[#c9c9ca] shadow-md py-3 rounded-lg flex items-center justify-center gap-2 disabled:opacity-50"
    >
      <img src="../../public/icons/microsoft.svg" width="28" /><span>Microsoft</span>
    </button>

    <p v-if="errorMsg" class="text-red-600 text-sm pt-2">{{ errorMsg }}</p>
  </div>
</template>
