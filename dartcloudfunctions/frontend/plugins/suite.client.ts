import { getApps, initializeApp } from 'firebase/app'
import { getAuth, GoogleAuthProvider, onAuthStateChanged, signInWithPopup, signOut } from 'firebase/auth'
import { parseSuiteWorkspace, suiteUuid, type SuiteWorkspace } from '~/utils/suiteWorkspace'

export default defineNuxtPlugin((nuxtApp) => {
  const config = useRuntimeConfig().public
  const apiBase = String(config.apiBaseUrl).replace(/\/$/, '')
  const configured = !nuxtApp?.$firebaseLocal && String(config.suiteEnabled) === 'true' && /^https:\/\/[^/]+/.test(apiBase) && [config.suiteFirebaseApiKey,
    config.suiteFirebaseAuthDomain, config.suiteFirebaseProjectId, config.suiteFirebaseAppId].every(Boolean)
  const app = configured ? getApps().find(a => a.name === 'aortem-suite') ?? initializeApp({
    apiKey: config.suiteFirebaseApiKey, authDomain: config.suiteFirebaseAuthDomain,
    projectId: config.suiteFirebaseProjectId, appId: config.suiteFirebaseAppId,
  }, 'aortem-suite') : null
  const auth = app ? getAuth(app) : null
  const context = useState<SuiteWorkspace | null>('dcf-suite-workspace', () => null)
  let organization = '', generation = 0
  let lastUid: string | null | undefined
  if (auth) onAuthStateChanged(auth, user => {
    const uid = user?.uid ?? null
    if (lastUid !== undefined && uid !== lastUid) { generation++; context.value = null }
    lastUid = uid
  })
  const request = async <T>(path: string, method: 'GET' | 'POST' | 'PUT' | 'DELETE' = 'GET', body?: object): Promise<T> => {
    if (!auth || !suiteUuid.test(organization)) throw new Error('Open your organization from the Aortem console.')
    if (!/^\/(?:session|functions(?:\/[A-Za-z0-9_-]{1,128})?)(?:\?after=[A-Za-z0-9_-]{1,128})?$/.test(path))
      throw new Error('Unsupported suite operation')
    const currentGeneration = generation, org = organization
    await auth.authStateReady()
    const user = auth.currentUser
    if (!user) { context.value = null; throw { data: { error: 'SUITE_SIGN_IN_REQUIRED' } } }
    let token: string
    try { token = await user.getIdToken() }
    catch (error: any) {
      if (['auth/user-disabled', 'auth/user-token-expired', 'auth/invalid-user-token'].includes(error?.code)) {
        context.value = null; throw { status: 401 }
      }
      throw error
    }
    if (generation !== currentGeneration || organization !== org || auth.currentUser?.uid !== user.uid)
      throw new Error('Your account changed. Please try again.')
    let result: T
    try {
      result = await $fetch<T>(`${apiBase}/api/suite${path}`, {
        method, body, headers: { Authorization: `Bearer ${token}`, 'X-Aortem-Organization': org },
        credentials: 'omit', redirect: 'error', retry: 0, timeout: 20000,
      })
    } catch (error: any) {
      if (generation === currentGeneration && [401,403].includes(error?.status ?? error?.statusCode)) context.value = null
      throw error
    }
    if (generation !== currentGeneration || organization !== org || auth.currentUser?.uid !== user.uid)
      throw new Error('Your account changed. Please try again.')
    return result
  }
  const load = async () => {
    const org = organization, currentGeneration = generation
    const verified = parseSuiteWorkspace(await request('/session'), org)
    if (organization !== org || generation !== currentGeneration) throw new Error('Your workspace changed.')
    context.value = verified
    return verified
  }
  return { provide: { suiteFunctions: {
    configured: Boolean(configured), context, request, load,
    begin(org: string) {
      if (!suiteUuid.test(org)) throw new Error('Open your organization from the Aortem console.')
      generation++; organization = org; context.value = null
    },
    async signIn() {
      if (!auth) throw new Error('Suite access is unavailable.')
      await signInWithPopup(auth, new GoogleAuthProvider())
      return load()
    },
    async logout() {
      generation++; context.value = null
      if (auth) await signOut(auth)
    },
  } } }
})
