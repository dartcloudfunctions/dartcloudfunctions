import { defineNuxtPlugin, useRuntimeConfig } from 'nuxt/app'
import { toast } from 'vue3-toastify'
import { productionOrigin, productionProject } from '../utils/firebaseTarget.mjs'
import { getAuth, onAuthStateChanged } from 'firebase/auth'
import { getMessaging, getToken, isSupported, onMessage } from 'firebase/messaging'

import { useApiBaseUrl } from '~/composables/useApiBaseUrl'
import { getDeviceHeaders } from '~/utils/deviceInfo'

async function registerMessagingServiceWorker() {
  if (!('serviceWorker' in navigator)) return null

  try {
    return await navigator.serviceWorker.register('/firebase-messaging-sw.js')
  } catch (error) {
    globalThis.console.warn('FCM service worker registration failed:', error)
    return null
  }
}

function waitForFirebaseUser(auth, timeoutMs = 5000) {
  if (auth.currentUser) return Promise.resolve(auth.currentUser)

  return new Promise((resolve) => {
    let unsubscribe = () => {}
    const timer = setTimeout(() => {
      unsubscribe()
      resolve(auth.currentUser)
    }, timeoutMs)

    unsubscribe = onAuthStateChanged(auth, (user) => {
      clearTimeout(timer)
      unsubscribe()
      resolve(user)
    })
  })
}

export default defineNuxtPlugin(async (nuxtApp) => {
  const runtimeConfig = useRuntimeConfig()
  const firebaseApp = nuxtApp.$firebaseApp

  if (nuxtApp.$firebaseLocal || window.location.origin !== productionOrigin ||
    firebaseApp?.options?.projectId !== productionProject || !firebaseApp.options.messagingSenderId) {
    // A worker from an older local build can survive a page reload.
    if (navigator.serviceWorker?.getRegistrations && window.location.origin !== productionOrigin) {
      const registrations = await navigator.serviceWorker.getRegistrations().catch(() => [])
      for (const reg of registrations) {
        const worker = reg.active || reg.waiting || reg.installing
        if (worker?.scriptURL === window.location.origin + '/firebase-messaging-sw.js') {
          await reg.unregister().catch(() => false)
        }
      }
    }
    return {
      provide: {
        fcm: {
          supported: false,
          ensurePermission: async () => 'denied',
          ensureToken: async () => null,
        },
      },
    }
  }

  const backendUrl = useApiBaseUrl()
  const supported = await isSupported().catch(() => false)
  const auth = getAuth(firebaseApp)
  const messaging = supported ? getMessaging(firebaseApp) : null
  const serviceWorkerRegistration = supported
    ? await registerMessagingServiceWorker()
    : null

  const ensurePermission = async () => {
    if (!('Notification' in globalThis)) return 'denied'
    if (Notification.permission === 'granted') return 'granted'
    return await Notification.requestPermission()
  }

  const ensureToken = async () => {
    if (!supported || !messaging) return null

    const vapidKey = runtimeConfig.public.firebaseVapidKey
    if (!vapidKey) {
      globalThis.console.warn(
        'Missing NUXT_PUBLIC_FIREBASE_VAPID_KEY; cannot register for web push.',
      )
      return null
    }

    const permission = await ensurePermission()
    if (permission !== 'granted') return null

    let token = await getToken(messaging, {
      vapidKey,
      serviceWorkerRegistration: serviceWorkerRegistration || undefined,
    }).catch((error) => {
      globalThis.console.warn('Failed to get FCM token:', error)
      return null
    })

    if (!token) {
      await waitForFirebaseUser(auth)
      token = await getToken(messaging, {
        vapidKey,
        serviceWorkerRegistration: serviceWorkerRegistration || undefined,
      }).catch((error) => {
        globalThis.console.warn('Failed to get FCM token on retry:', error)
        return null
      })
    }

    if (!token) return null

    try {
      localStorage.setItem('fcmToken', token)
    } catch (_) {}

    try {
      const user = auth.currentUser || (await waitForFirebaseUser(auth, 1500))
      if (!user) return token

      const idToken = await user.getIdToken(true)
      const deviceHeaders = getDeviceHeaders()
      const deviceId = deviceHeaders['x-client-device-id']

      if (!deviceId) {
        globalThis.console.warn('Skipping push token registration: missing device id.')
        return token
      }

      const response = await fetch(`${backendUrl}/api/setting/notification/push-tokens`, {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          Authorization: `Bearer ${idToken}`,
        },
        body: JSON.stringify({
          device_id: deviceId,
          token,
          platform: 'web',
          device_name: deviceHeaders['x-device-name'],
          device_type: deviceHeaders['x-device-type'],
          user_agent: navigator.userAgent,
        }),
      })

      if (!response.ok) {
        const raw = await response.text()
        throw new Error(
          `Push token registration failed (${response.status}): ${raw || 'No response body'}`,
        )
      }
    } catch (error) {
      globalThis.console.warn('Failed to register push token with backend:', error)
    }

    return token
  }

  if (supported && messaging) {
    onMessage(messaging, (payload) => {
      const title = payload?.notification?.title || payload?.data?.title
      const body = payload?.notification?.body || payload?.data?.body

      if (title || body) {
        toast.info(`${title || 'Notification'}${body ? ` - ${body}` : ''}`)
      }
    })
  }

  return {
    provide: {
      fcm: {
        supported,
        ensurePermission,
        ensureToken,
      },
    },
  }
})
