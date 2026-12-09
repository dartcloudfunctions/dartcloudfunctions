export interface AdminSessionUser {
  userId: string
  email: string
  displayName: string
  role: string
  isActive: boolean
  photoUrl?: string | null
  avatarUrl?: string | null
}

interface PersistedAdminSession {
  token: string
  user: AdminSessionUser
}

const ADMIN_SESSION_KEY = 'dcf_admin_session'

export function useAdminSession() {
  const session = useState<PersistedAdminSession | null>('admin-session', () => null)

  const persistSession = (nextSession: PersistedAdminSession) => {
    session.value = nextSession
    useCookie('auth_token', { path: '/', sameSite: 'lax', maxAge: 60 * 60 }).value = nextSession.token

    if (import.meta.client) {
      localStorage.setItem(ADMIN_SESSION_KEY, JSON.stringify(nextSession))
      localStorage.setItem('auth_token', nextSession.token)
      localStorage.setItem('auth_user', JSON.stringify(nextSession.user))
    }
  }

  const hydrateSession = () => {
    if (!import.meta.client) {
      return session.value
    }

    if (session.value) {
      return session.value
    }

    const raw = localStorage.getItem(ADMIN_SESSION_KEY)
    if (!raw) {
      return null
    }

    try {
      const parsed = JSON.parse(raw) as PersistedAdminSession
      session.value = parsed
      return parsed
    } catch {
      localStorage.removeItem(ADMIN_SESSION_KEY)
      return null
    }
  }

  const clearSession = () => {
    session.value = null
    useCookie('auth_token', { path: '/' }).value = null

    if (import.meta.client) {
      localStorage.removeItem(ADMIN_SESSION_KEY)
      localStorage.removeItem('auth_token')
      localStorage.removeItem('auth_user')
    }
  }

  return {
    session,
    persistSession,
    hydrateSession,
    clearSession,
  }
}
