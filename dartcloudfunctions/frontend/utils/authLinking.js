import {
  EmailAuthProvider,
  GithubAuthProvider,
  GoogleAuthProvider,
  OAuthProvider,
  fetchSignInMethodsForEmail,
} from 'firebase/auth'

const PROVIDER_LABELS = Object.freeze({
  password: 'Email/password',
  'google.com': 'Google',
  'github.com': 'GitHub',
  'microsoft.com': 'Microsoft',
})

export function normalizeAuthEmail(email) {
  const normalized = email?.toString().trim().toLowerCase()
  return normalized ? normalized : null
}

export function providerLabel(providerId) {
  return PROVIDER_LABELS[providerId] ?? providerId ?? 'another sign-in method'
}

export function formatSignInMethods(methods = []) {
  const labels = methods.map(providerLabel)
  if (labels.length === 0) {
    return 'another sign-in method'
  }
  if (labels.length === 1) {
    return labels[0]
  }
  if (labels.length === 2) {
    return `${labels[0]} or ${labels[1]}`
  }

  return `${labels.slice(0, -1).join(', ')}, or ${labels.at(-1)}`
}

function extractPendingCredential(error) {
  const extractors = [
    () => GoogleAuthProvider.credentialFromError(error),
    () => GithubAuthProvider.credentialFromError(error),
    () => OAuthProvider.credentialFromError(error),
  ]

  for (const getCredential of extractors) {
    try {
      const credential = getCredential()
      if (credential != null) {
        return credential
      }
    } catch (_) {
      // Keep trying other provider extractors.
    }
  }

  return null
}

export async function buildProviderLinkIntent(auth, error, attemptedProviderId) {
  const email = normalizeAuthEmail(error?.customData?.email ?? error?.email)
  if (!email) {
    return null
  }

  const pendingCredential = extractPendingCredential(error)
  if (!pendingCredential) {
    return null
  }

  const existingMethods = await fetchSignInMethodsForEmail(auth, email)

  return {
    type: 'provider-credential',
    email,
    existingMethods: [...existingMethods],
    existingMethodLabels: existingMethods.map(providerLabel),
    attemptedProviderId,
    attemptedProviderLabel: providerLabel(attemptedProviderId),
    pendingCredential,
  }
}

export function createPasswordLinkIntent(email, passwordToLink, existingMethods) {
  return {
    type: 'password-credential',
    email: normalizeAuthEmail(email),
    passwordToLink,
    existingMethods: [...existingMethods],
    existingMethodLabels: existingMethods.map(providerLabel),
  }
}

export function createPasswordCredential(intent) {
  if (!intent || intent.type !== 'password-credential') {
    return null
  }

  if (!intent.email || !intent.passwordToLink) {
    return null
  }

  return EmailAuthProvider.credential(intent.email, intent.passwordToLink)
}

export function matchesLinkIntentEmail(intent, email) {
  if (!intent) {
    return false
  }

  return normalizeAuthEmail(intent.email) === normalizeAuthEmail(email)
}

export function describeLinkIntent(intent) {
  if (!intent) {
    return ''
  }

  const existingMethods = formatSignInMethods(intent.existingMethods)

  if (intent.type === 'provider-credential') {
    if (intent.existingMethods.includes('password')) {
      return `This email already has an account. Sign in with your password to link ${intent.attemptedProviderLabel} to the same profile.`
    }

    return `This email already uses ${existingMethods}. Continue with ${existingMethods} below and we will link ${intent.attemptedProviderLabel} to the same profile.`
  }

  return `This email already uses ${existingMethods}. Continue with ${existingMethods} below and we will attach the password you just entered to the same profile.`
}
