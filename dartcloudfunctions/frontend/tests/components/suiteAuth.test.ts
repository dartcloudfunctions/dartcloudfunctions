import { ref } from 'vue'
import { beforeEach, afterEach, describe, expect, it, vi } from 'vitest'
const f = vi.hoisted(() => ({ auth: null as any, change: null as any }))
vi.mock('firebase/app', () => ({ getApps: () => [], initializeApp: () => ({}) }))
vi.mock('firebase/auth', () => ({ getAuth: () => f.auth, GoogleAuthProvider: class {},
  onAuthStateChanged: (_: any, fn: any) => { f.change = fn; fn(f.auth.currentUser) },
  signInWithPopup: vi.fn(), signOut: async () => { f.auth.currentUser = null; f.change(null) } }))
const org = '11111111-1111-4111-8111-111111111111'
let fetcher: any
let suiteEnabled: string | boolean
beforeEach(() => {
  vi.resetModules()
  suiteEnabled = 'true'
  f.auth = { currentUser: { uid: 'owner', getIdToken: vi.fn(async () => 'token') }, authStateReady: async () => {} }
  fetcher = vi.fn(async () => ({}))
  vi.stubGlobal('$fetch', fetcher)
  vi.stubGlobal('defineNuxtPlugin', (fn: any) => fn)
  vi.stubGlobal('useRuntimeConfig', () => ({ public: { apiBaseUrl: 'https://api.example.com', suiteEnabled,
    suiteFirebaseApiKey: 'key', suiteFirebaseProjectId: 'project', suiteFirebaseAuthDomain: 'auth.example.com', suiteFirebaseAppId: 'app' } }))
  vi.stubGlobal('useState', (_: any, init: any) => ref(init()))
})
afterEach(() => vi.unstubAllGlobals())
async function client() { const plugin = (await import('../../plugins/suite.client')).default as any; const client = plugin().provide.suiteFunctions; client.begin(org); return client }

describe('suite authentication boundary', () => {
  it('accepts a boolean enabled flag from the generated preview config', async () => {
    suiteEnabled = true
    const c = await client(); await c.request('/functions')
    expect(fetcher).toHaveBeenCalledOnce()
  })
  it('uses the canonical organization and never legacy cookies', async () => {
    const c = await client(); await c.request('/functions')
    expect(fetcher).toHaveBeenCalledWith('https://api.example.com/api/suite/functions', expect.objectContaining({
      headers: { Authorization: 'Bearer token', 'X-Aortem-Organization': org }, credentials: 'omit', redirect: 'error', retry: 0 }))
  })
  it('requires sign-in before sending a request', async () => {
    const c = await client(); f.auth.currentUser = null; f.change(null)
    await expect(c.request('/functions')).rejects.toMatchObject({ data: { error: 'SUITE_SIGN_IN_REQUIRED' } })
    expect(fetcher).not.toHaveBeenCalled()
  })
  it('rejects a response that arrives after the account changes', async () => {
    const c = await client(); let finish: any
    fetcher.mockImplementation(() => new Promise(resolve => { finish = resolve }))
    const pending = c.request('/functions'); await vi.waitFor(() => expect(fetcher).toHaveBeenCalled())
    c.context.value = { role: 'owner' }; f.auth.currentUser = { uid: 'other' }; f.change(f.auth.currentUser)
    finish({ functions: [{ name: 'Private' }] })
    await expect(pending).rejects.toThrow('account changed')
    expect(c.context.value).toBeNull()
  })
  it('clears membership when the server revokes access', async () => {
    const c = await client(); c.context.value = { role: 'owner' }; fetcher.mockRejectedValue({ status: 403 })
    await expect(c.request('/functions')).rejects.toMatchObject({ status: 403 }); expect(c.context.value).toBeNull()
  })
  it('cannot call a legacy endpoint', async () => {
    const c = await client(); await expect(c.request('/billing/subscription')).rejects.toThrow('Unsupported suite operation')
    expect(fetcher).not.toHaveBeenCalled()
  })
})
