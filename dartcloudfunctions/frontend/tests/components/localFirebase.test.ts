import { afterEach, expect, it, vi } from 'vitest'

vi.mock('nuxt/app', () => ({
  defineNuxtPlugin: (plugin: unknown) => plugin,
  useRuntimeConfig: () => ({ public: {} }),
}))
vi.mock('vue3-toastify', () => ({ toast: {} }))
vi.mock('firebase/messaging', () => ({ isSupported: vi.fn() }))
vi.mock('~/utils/deviceInfo', () => ({ getDeviceHeaders: vi.fn() }))

afterEach(() => vi.unstubAllGlobals())

it('removes only the stale local messaging worker and never requests push permission', async () => {
  const removeOld = vi.fn().mockResolvedValue(true)
  const removeOther = vi.fn()
  const register = vi.fn()
  vi.stubGlobal('navigator', { serviceWorker: { register, getRegistrations: async () => [
    { active: { scriptURL: location.origin + '/firebase-messaging-sw.js' }, unregister: removeOld },
    { active: { scriptURL: location.origin + '/other.js' }, unregister: removeOther },
  ] } })
  const plugin = (await import('../../plugins/99-firebase-messaging.client.js')).default as any
  const { provide } = await plugin({ $firebaseLocal: true })
  expect(removeOld).toHaveBeenCalledOnce()
  expect(removeOther).not.toHaveBeenCalled()
  expect(register).not.toHaveBeenCalled()
  expect(await provide.fcm.ensurePermission()).toBe('denied')
  expect(await provide.fcm.ensureToken()).toBeNull()
})

it('keeps the optional second Firebase app disabled in local mode', async () => {
  vi.stubGlobal('defineNuxtPlugin', (plugin: unknown) => plugin)
  vi.stubGlobal('useState', () => ({ value: null }))
  vi.stubGlobal('useRuntimeConfig', () => ({ public: {
    apiBaseUrl: 'https://example.org', suiteEnabled: true, suiteFirebaseApiKey: 'example',
    suiteFirebaseProjectId: 'sample', suiteFirebaseAppId: 'app', suiteFirebaseAuthDomain: 'example.org',
  } }))
  const plugin = (await import('../../plugins/suite.client')).default as any
  expect(plugin({ $firebaseLocal: true }).provide.suiteFunctions.configured).toBe(false)
})
