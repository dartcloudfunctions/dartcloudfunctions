import { auth, oidcProvider } from '../firebase-config'
import { signInWithPopup, OAuthProvider } from 'firebase/auth'
import axios from 'axios'
import { useApiBaseUrl } from '../composables/useApiBaseUrl'
import { useAdminSession } from '../composables/useAdminSession'

export async function signInWithSSO() {
  try {
    const provider = new OAuthProvider('oidc.oidc.aortem-workspace')

    provider.setCustomParameters({
      hd: 'aortem.io'
    })

    provider.addScope('email')
    provider.addScope('profile')

    const result = await signInWithPopup(auth, provider)

    const idToken = await result.user.getIdToken()
    const { persistSession } = useAdminSession()

    const response = await axios.post(
      `${useApiBaseUrl()}/auth/sso`,
      { idToken }
    )

    // ✅ Store backend admin ID
    const adminId = response.data?.user?.userId
    if (adminId) {
      localStorage.setItem('adminId', adminId)
    }

    // ✅ Store Firebase token
    localStorage.setItem('idToken', idToken)

    // Optional
    localStorage.setItem('adminUser', JSON.stringify(response.data))

    if (response.data?.user?.email) {
      persistSession({
        token: idToken,
        user: {
          userId: response.data.user.userId,
          email: response.data.user.email,
          displayName: response.data.user.displayName || response.data.user.email,
          role: response.data.user.role || 'viewer',
          isActive: response.data.user.isActive !== false,
          photoUrl: response.data.user.photoUrl || null,
          avatarUrl: response.data.user.avatarUrl || response.data.user.photoUrl || null,
        },
      })
    }

    return response.data

  } catch (error) {
    console.error('SSO Error:', error)
    throw error
  }
}
