const AUTH_STATUS_CODES = new Set([401, 403])

const SESSION_EXPIRATION_MARKERS = [
  'invalid or expired firebase id token',
  'expired firebase id token',
  'invalid firebase id token',
  'token-expired',
  'token expired',
  'token has expired',
  'token-verification-failed',
]

function valueToSearchText(value: unknown): string {
  if (value === null || value === undefined) return ''

  if (typeof value === 'string') return value

  if (value instanceof Error) {
    return `${value.name} ${value.message}`
  }

  try {
    return JSON.stringify(value)
  } catch {
    return String(value)
  }
}

export function isSessionExpirationText(value: unknown): boolean {
  const text = valueToSearchText(value).toLowerCase()
  return SESSION_EXPIRATION_MARKERS.some((marker) => text.includes(marker))
}

export function isSessionExpiredPayload(payload: unknown): boolean {
  return isSessionExpirationText(payload)
}

export function shouldHandleSessionExpiredStatus(status: unknown): boolean {
  return AUTH_STATUS_CODES.has(Number(status))
}

type SessionExpiredResponseOptions = {
  treatAuthStatusAsSessionExpired?: boolean
}

export async function isSessionExpiredResponse(
  response: Response,
  options: SessionExpiredResponseOptions = {},
): Promise<boolean> {
  const treatAuthStatusAsSessionExpired = options.treatAuthStatusAsSessionExpired ?? true

  if (response.ok) {
    return false
  }

  try {
    const text = await response.clone().text()
    if (isSessionExpirationText(text)) {
      return true
    }
  } catch {
    // Fall back to status handling below.
  }

  return treatAuthStatusAsSessionExpired && shouldHandleSessionExpiredStatus(response.status)
}

export async function isSessionExpiredAxiosResponse(response: {
  status?: number
  data?: unknown
}): Promise<boolean> {
  if (shouldHandleSessionExpiredStatus(response?.status)) {
    return true
  }

  return isSessionExpiredPayload(response?.data)
}

export function isSessionExpiredError(error: unknown): boolean {
  const response = (error as { response?: { status?: number; data?: unknown } } | null)?.response

  if (response && shouldHandleSessionExpiredStatus(response.status)) {
    return true
  }

  return isSessionExpirationText(response?.data ?? error)
}
