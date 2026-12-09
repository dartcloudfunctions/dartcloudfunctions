/**
 * authVerification.js
 *
 * Returns true if the user signed in with ANY OAuth provider
 * (Google, GitHub, Microsoft, etc.) — not email/password.
 *
 * Accepts an optional fallback list of provider IDs captured
 * BEFORE reload(), because reload() can temporarily clear providerData.
 *
 * @param {import('firebase/auth').User} user
 * @param {string[]} originalProviderIds - captured before reload()
 * @returns {boolean}
 */
export function isOAuthUser(user, originalProviderIds = []) {
  // Check live providerData first
  const liveProviders = user?.providerData || []
  const liveIsOAuth = liveProviders.some(
    (p) => p?.providerId && p.providerId !== 'password'
  )
  if (liveIsOAuth) return true

  // Fallback: check IDs captured before reload()
  return originalProviderIds.some((id) => id && id !== 'password')
}

/**
 * Returns true if this user MUST verify email before logging in.
 *
 * - OAuth users (Google, GitHub, Microsoft) → NEVER require verification
 * - Email/password users → require if emailVerified is false
 *
 * @param {import('firebase/auth').User} user
 * @param {string[]} originalProviderIds - captured before reload()
 * @returns {boolean}
 */
export function shouldRequireEmailVerification(user, originalProviderIds = []) {
  // OAuth users are always trusted — their email is verified by the provider
  if (isOAuthUser(user, originalProviderIds)) return false

  // Only block pure email/password users who haven't verified
  return Boolean(user?.email && !user?.emailVerified)
}