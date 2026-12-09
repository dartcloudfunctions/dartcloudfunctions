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
import { useApiBaseUrl } from '../composables/useApiBaseUrl'

const getBackendUrl = () => useApiBaseUrl()
//
// Helper: Get Auth Instance (Nuxt safe)
let authInstance = null
const getAuthInstance = () => {
  if (authInstance) return authInstance
  try {
    const { $firebaseAuth } = useNuxtApp()
    if ($firebaseAuth) {
      authInstance = $firebaseAuth
      return authInstance
    }
  } catch (e) {}
  authInstance = firebaseGetAuth()
  return authInstance
}

// Helper: Store User Info
const storeUserInfo = async (user) => {
  const idToken = await user.getIdToken(true)
  localStorage.setItem('idToken', idToken)
  localStorage.setItem('userEmail', user.email || '')
  localStorage.setItem('userUID', user.uid || '')
}

const exchangeSSOToken = async (idToken, email) => {
  try {
    console.log('📧 SSO Email:', email)

    const res = await fetch(`${getBackendUrl()}/auth/sso`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ idToken, email })
    })

    if (!res.ok) {
      const errorText = await res.text()
      throw new Error(`SSO Failed (${res.status}): ${errorText}`)
    }

    const data = await res.json()

    if (data.user?.userId) {
      localStorage.setItem('adminId', data.user.userId)
    }

    const token = data.access_token || data.token || data.jwt
    if (token) localStorage.setItem('admin_token', token)

    return data
  } catch (err) {
    console.error('❌ SSO Exchange Failed:', err)
    throw err
  }
}


// 📧 Login with Email/Password
export const loginWithEmail = async (email, password) => {
  const auth = getAuthInstance()

  const result = await signInWithEmailAndPassword(auth, email, password)
  await result.user.reload()

  const idToken = await result.user.getIdToken(true)

  await storeUserInfo(result.user)
  await exchangeSSOToken(idToken, email)

  return result.user
}



// ✍️ Register with Email/Password
export const registerWithEmail = async (email, password) => {
  const auth = getAuthInstance()
  
  // 1. Firebase Create User
  const result = await createUserWithEmailAndPassword(auth, email, password)
  await storeUserInfo(result.user)

  // 2. Exchange Token with Backend
  const idToken = await result.user.getIdToken(true)
  await exchangeSSOToken(idToken)

  return result.user
}

// 🌐 Social Login Handler (Generic)
const handleSocialLogin = async (provider) => {
  const auth = getAuthInstance()
  const result = await signInWithPopup(auth, provider)

  // 🔥 Force reload user to get email
  await result.user.reload()

  const email = result.user.email
  const idToken = await result.user.getIdToken(true)

  console.log("SSO Email:", email)

  if (!email) {
    throw new Error("Email not found in SSO profile")
  }

  await storeUserInfo(result.user)
  await exchangeSSOToken(idToken, email)

  return result.user
}



// Exports for Socials
export const signInWithGoogle = () => handleSocialLogin(new GoogleAuthProvider());
export const signInWithGithub = () => handleSocialLogin(new GithubAuthProvider());
export const signInWithMicrosoft = () => handleSocialLogin(new OAuthProvider('microsoft.com'));

// 📧 Forgot Password
export const sendPasswordResetEmail = async (email) => {
  const auth = getAuthInstance()
  await firebaseSendPasswordResetEmail(auth, email)
}

// 🚪 Logout
export const logout = async () => {
  const auth = getAuthInstance()
  await signOut(auth)
  localStorage.clear()
}

// ✨ Send Magic Link
export const sendMagicLink = async (email) => {
  const res = await fetch(`${getBackendUrl()}/auth/passwordless/send`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ email })
  })

  if (!res.ok) {
    const err = await res.text()
    throw new Error(err || 'Failed to send magic link')
  }

  return res.json()
}

// ✨ Verify Magic Link Token (this returns ADMIN JWT)
export const verifyMagicLink = async (token) => {
  const res = await fetch(`${getBackendUrl()}/passwordless/verify`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ token })
  })

  if (!res.ok) {
    const err = await res.text()
    throw new Error(err || 'Magic link verification failed')
  }

  const data = await res.json()

  const adminJwt = data.token || data.access_token || data.jwt
  if (!adminJwt) throw new Error('Admin JWT not returned')

  localStorage.setItem('access', adminJwt)   // 🔥 this is what adminApi.js uses
  return data
}


// 🔐 Backend Email/Password Login (NO SSO, Direct API)
export const loginWithBackendEmailPassword = async (email, password) => {
  const res = await fetch(`${getBackendUrl()}/auth/email-password`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ email, password })
  })

  if (!res.ok) {
    const err = await res.text()
    throw new Error(err || 'Email/Password login failed')
  }

  const data = await res.json()

  // Save adminId
  if (data.user?.userId) {
    localStorage.setItem('adminId', data.user.userId)
  }

  // Save admin token
  const token = data.token || data.access_token || data.jwt
  if (token) {
    localStorage.setItem('admin_token', token)
  } else {
    throw new Error('Admin token missing in email/password login response')
  }

  return data
}
