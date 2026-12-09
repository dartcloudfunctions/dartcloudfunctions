<template>
  <main class="min-h-screen flex items-center justify-center bg-[#f8fafc] px-6">
    <section class="w-full max-w-md rounded-2xl border border-slate-200 bg-white p-8 shadow-sm">
      <p class="text-xs font-semibold uppercase tracking-[0.18em] text-[#42489e]">
        QA session
      </p>
      <h1 class="mt-3 text-2xl font-semibold text-slate-950">
        {{ title }}
      </h1>
      <p class="mt-3 text-sm leading-6 text-slate-600">
        {{ message }}
      </p>
    </section>
  </main>
</template>

<script setup>
/* global URLSearchParams, window, localStorage, document, fetch */
import { onMounted, ref } from 'vue'
import { useNuxtApp } from 'nuxt/app'
import { useRouter } from 'vue-router'
import { GoogleAuthProvider, signInWithCredential, signOut } from 'firebase/auth'
import { useApiBaseUrl } from '~/composables/useApiBaseUrl'

const WORKSPACE_AGENT_EMAIL = 'workspaceagent@aortem.io'

const title = ref('Preparing authenticated browser')
const message = ref('Creating a real Firebase and backend session for QA.')
const router = useRouter()

const getHashParams = () => new URLSearchParams(window.location.hash.replace(/^#/, ''))

const safeRedirect = (value) => {
  const redirect = value?.trim() || '/plan'
  if (!redirect.startsWith('/') || redirect.startsWith('//') || redirect === '/qa-login') {
    return '/plan'
  }
  return redirect
}

const setJson = (key, value) => {
  localStorage.setItem(key, JSON.stringify(value ?? null))
}

const storeBackendAuthContext = (payload) => {
  const data = payload?.data || payload
  if (!data || typeof data !== 'object') return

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

  localStorage.setItem(
    'activeTenantId',
    data.active_tenant_id || data.user?.tenant_id || '',
  )
  localStorage.setItem('activeTenantRole', data.active_tenant_role || '')
  localStorage.setItem(
    'canonicalTenantId',
    data.canonical_tenant_id || data.user?.tenant_id || '',
  )
  localStorage.setItem('canonicalRole', data.canonical_role || data.user?.role || '')
  localStorage.setItem('current_organization', organizationName)
  localStorage.setItem('organization_name', organizationName)
  setJson('tenantMemberships', memberships)
  setJson('backendAuthContext', data)
}

const persistSession = async (user, idToken, backendPayload) => {
  localStorage.setItem('idToken', idToken)
  localStorage.setItem('userEmail', user.email || '')
  localStorage.setItem('userName', user.displayName || '')
  localStorage.setItem('userUID', user.uid || '')
  storeBackendAuthContext(backendPayload)
}

onMounted(async () => {
  try {
    const params = getHashParams()
    const accessToken = params.get('access_token')
    const redirect = safeRedirect(params.get('redirect'))
    window.history.replaceState({}, document.title, '/qa-login')

    if (!accessToken) {
      throw new Error('Missing access token. Generate a workspace-agent token first.')
    }

    const { $firebaseAuth } = useNuxtApp()
    if (!$firebaseAuth) {
      throw new Error('Firebase Auth is not initialized.')
    }

    const credential = GoogleAuthProvider.credential(null, accessToken)
    const result = await signInWithCredential($firebaseAuth, credential)
    const email = result.user.email?.toLowerCase() || ''

    if (email !== WORKSPACE_AGENT_EMAIL) {
      await signOut($firebaseAuth)
      throw new Error(`QA login only supports ${WORKSPACE_AGENT_EMAIL}.`)
    }

    const idToken = await result.user.getIdToken(true)
    const response = await fetch(`${useApiBaseUrl()}/api/v1/auth/signin/google`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ idToken }),
    })

    const payload = await response.json().catch(() => null)
    if (!response.ok) {
      throw new Error(payload?.message || `Backend auth failed with ${response.status}.`)
    }

    await persistSession(result.user, idToken, payload)
    title.value = 'QA session ready'
    message.value = `Signed in as ${email}. Redirecting...`
    await router.replace(redirect)
  } catch (error) {
    title.value = 'QA session failed'
    message.value = error?.message || 'Unable to create the QA session.'
  }
})
</script>
