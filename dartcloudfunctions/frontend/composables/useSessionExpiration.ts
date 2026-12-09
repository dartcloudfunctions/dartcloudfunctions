import { navigateTo, useNuxtApp, useState } from '#app'
import { signOut } from 'firebase/auth'

const LOGIN_PATH = '/login'

function clearStoredAuthState() {
  if (typeof localStorage === 'undefined') return

  localStorage.removeItem('idToken')
  localStorage.removeItem('userEmail')
  localStorage.removeItem('userId')
}

export function useSessionExpiration() {
  const isSessionExpiredVisible = useState('session-expired-visible', () => false)
  const hasSessionExpired = useState('session-expired-triggered', () => false)

  function triggerSessionExpired() {
    if (hasSessionExpired.value) return

    hasSessionExpired.value = true
    isSessionExpiredVisible.value = true
    clearStoredAuthState()
  }

  async function confirmSessionExpired() {
    isSessionExpiredVisible.value = false
    clearStoredAuthState()

    const { $firebaseAuth } = useNuxtApp() as any
    if ($firebaseAuth) {
      await signOut($firebaseAuth).catch(() => undefined)
    }

    await navigateTo(LOGIN_PATH)
  }

  return {
    isSessionExpiredVisible,
    triggerSessionExpired,
    confirmSessionExpired,
  }
}
