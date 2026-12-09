/* eslint-env browser */
/* global fetch, localStorage, console */
import {
  GoogleAuthProvider,
  GithubAuthProvider,
  OAuthProvider,
  signInWithPopup,
  signInWithEmailAndPassword,
  createUserWithEmailAndPassword,
  signOut,
  sendPasswordResetEmail as firebaseSendPasswordResetEmail,
  updatePassword as firebaseUpdatePassword,
  getAuth as firebaseGetAuth,
} from 'firebase/auth'
import { useNuxtApp } from '#app'
import { getDeviceHeaders } from '~/utils/deviceInfo'
import { getPreferredTenantId } from '~/utils/tenantAuthContext'
import { useApiBaseUrl } from '../composables/useApiBaseUrl'

// ✅ Get auth instance directly
let authInstance = null

const getAuthInstance = () => {
  if (authInstance) return authInstance

  // Try to get from Nuxt app context
  try {
    const { $firebaseAuth } = useNuxtApp()
    if ($firebaseAuth) {
      authInstance = $firebaseAuth
      return authInstance
    }
  } catch {
    // Not in Nuxt context, fallback to getAuth
  }

  // Fallback to firebaseGetAuth()
  authInstance = firebaseGetAuth()
  return authInstance
}

const getBackendUrl = () => useApiBaseUrl()

// ✅ Backend availability flag
let isBackendAvailable = true
let backendStatusPromise = null

// ✅ Initialize backend check
export const initBackend = () => {
  if (backendStatusPromise) return backendStatusPromise

  backendStatusPromise = (async () => {
    try {
      const res = await fetch(`${getBackendUrl()}/health`, { cache: 'no-store' })
      isBackendAvailable = res.ok
      if (!res.ok) console.warn(`⚠️ Backend responded with status: ${res.status}`)
      else console.info('✅ Backend is reachable.')
    } catch {
      console.warn('⚠️ Backend is not reachable, Firebase-only mode.')
      isBackendAvailable = false
    }
  })()

  return backendStatusPromise
}

// ✅ Store user info
const storeUserInfo = async (user) => {
  const idToken = await user.getIdToken()
  localStorage.setItem('idToken', idToken)
  localStorage.setItem('userEmail', user.email || '')
  localStorage.setItem('userName', user.displayName || '')
  localStorage.setItem('userUID', user.uid || '')
}

const storeBackendAuthContext = payload => {
  const data = payload?.data
  if (!data || !globalThis.localStorage) return

  const setJson = (key, value) => {
    globalThis.localStorage?.setItem(key, JSON.stringify(value ?? null))
  }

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
  setJson('tenantMemberships', data.tenants || [])
  setJson('backendAuthContext', data)
}

// ✅ Send token to backend
const sendTokenToBackend = async (idToken, endpoint) => {
  await backendStatusPromise
  if (!isBackendAvailable) return

  try {
    const res = await fetch(`${getBackendUrl()}${endpoint}`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', ...getDeviceHeaders() },
      body: JSON.stringify({
        idToken,
        tenant_id: getPreferredTenantId(),
      }),
    })

    if (!res.ok) console.warn(`❌ Backend responded with ${res.status}`)
    const payload = await res.json()
    storeBackendAuthContext(payload)
    return payload
  } catch (error) {
    console.warn(`❌ Error contacting backend: ${error.message}`)
  }
}

const AUTH_STORAGE_KEYS = [
  'idToken',
  'userEmail',
  'userName',
  'userUID',
  'auth_token',
  'auth_user',
  'token',
  'authToken',
]

export const clearStoredAuthSession = () => {
  if (typeof localStorage === 'undefined') return

  for (const key of AUTH_STORAGE_KEYS) {
    localStorage.removeItem(key)
  }
}

// 🌐 Google Sign-In
export const signInWithGoogle = async () => {
  const auth = getAuthInstance()
  const provider = new GoogleAuthProvider()
  provider.addScope('email')
  provider.addScope('profile')
  const result = await signInWithPopup(auth, provider)
  await storeUserInfo(result.user)
  const idToken = await result.user.getIdToken()
  await sendTokenToBackend(idToken, '/api/v1/auth/signin/google')
  return result.user
}

// 🌐 GitHub Sign-In
export const signInWithGithub = async () => {
  const auth = getAuthInstance()
  const provider = new GithubAuthProvider()
  const result = await signInWithPopup(auth, provider)
  await storeUserInfo(result.user)
  const idToken = await result.user.getIdToken()
  await sendTokenToBackend(idToken, '/api/v1/auth/signin/github')
  return result.user
}

// 🌐 Microsoft Sign-In
export const signInWithMicrosoft = async () => {
  const auth = getAuthInstance()
  const provider = new OAuthProvider('microsoft.com')
  const result = await signInWithPopup(auth, provider)
  await storeUserInfo(result.user)
  const idToken = await result.user.getIdToken()
  await sendTokenToBackend(idToken, '/api/v1/auth/signin/microsoft')
  return result.user
}

// 📧 Login with Email/Password
export const loginWithEmail = async (email, password) => {
  const auth = getAuthInstance()
  const result = await signInWithEmailAndPassword(auth, email, password)
  await storeUserInfo(result.user)
  const idToken = await result.user.getIdToken()
  await sendTokenToBackend(idToken, '/api/v1/auth/login')
  return result.user
}

// ✍️ Register with Email/Password
export const registerWithEmail = async (email, password) => {
  const auth = getAuthInstance()
  const result = await createUserWithEmailAndPassword(auth, email, password)
  await storeUserInfo(result.user)
  const idToken = await result.user.getIdToken()
  await sendTokenToBackend(idToken, '/api/v1/auth/signup')
  return result.user
}

// 🚪 Logout
export const logout = async () => {
  try {
    const auth = getAuthInstance()
    await signOut(auth)
    console.log('🔓 Signed out from Firebase')
  } catch (error) {
    console.error('❌ Logout failed:', error)
    throw error
  } finally {
    clearStoredAuthSession()

    if (isBackendAvailable) {
      await fetch(`${getBackendUrl()}/api/v1/auth/logout`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', ...getDeviceHeaders() },
      }).catch((error) => {
        console.warn(`❌ Backend logout failed: ${error.message}`)
      })
    }
  }
}

// 📧 Send password reset email
export const sendPasswordResetEmail = async (email) => {
  try {
    const auth = getAuthInstance()
    console.log('🔍 Auth instance:', auth) // Debug log
    await firebaseSendPasswordResetEmail(auth, email)
    console.log(`✅ Reset email sent to ${email}`)
  } catch (error) {
    console.error('❌ Password reset failed:', error)
    throw error
  }
}

// 🔑 Update current user's password
export const updatePassword = async (newPassword) => {
  try {
    const auth = getAuthInstance()
    if (!auth.currentUser) throw new Error('No user signed in')
    await firebaseUpdatePassword(auth.currentUser, newPassword)
    console.log('✅ Password updated successfully')
  } catch (error) {
    console.error('❌ Update password failed:', error)
    throw error
  }
}

// ✅ Getters for stored data
export const getUserEmail = () => localStorage.getItem('userEmail')
export const getUserName = () => localStorage.getItem('userName')
export const getIdToken = () => localStorage.getItem('idToken')
export const getActiveTenantId = () => localStorage.getItem('activeTenantId')
export const getActiveTenantRole = () => localStorage.getItem('activeTenantRole')
export const getCanonicalTenantId = () => localStorage.getItem('canonicalTenantId')
export const getCanonicalRole = () => localStorage.getItem('canonicalRole')

// Export auth getter for direct use
export const getAuthForComponent = getAuthInstance
