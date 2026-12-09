import { describe, expect, it } from 'vitest'
import {
  isSessionExpirationText,
  isSessionExpiredError,
  isSessionExpiredPayload,
  isSessionExpiredResponse,
  shouldHandleSessionExpiredStatus,
} from '../../utils/sessionExpiration'

describe('session expiration detection', () => {
  it('treats unauthorized responses as session expiration', () => {
    expect(shouldHandleSessionExpiredStatus(401)).toBe(true)
    expect(shouldHandleSessionExpiredStatus(403)).toBe(true)
  })

  it('can ignore status-only unauthorized responses without a protected request marker', async () => {
    const response = new Response(JSON.stringify({ error: 'Unauthorized' }), {
      status: 401,
    })

    await expect(
      isSessionExpiredResponse(response, {
        treatAuthStatusAsSessionExpired: false,
      }),
    ).resolves.toBe(false)
  })

  it('detects Firebase token expiration payloads', () => {
    expect(
      isSessionExpiredPayload({
        error: 'Invalid or expired Firebase ID token',
        details: 'FirebaseAuthException: token-verification-failed - token-expired - Token has expired',
      }),
    ).toBe(true)
  })

  it('detects Firebase token expiration text in failed fetch responses', async () => {
    const response = new Response(
      JSON.stringify({
        details: 'Failed to verify token: FirebaseAuthException: token-expired - Token has expired',
      }),
      { status: 500 },
    )

    await expect(isSessionExpiredResponse(response)).resolves.toBe(true)
  })

  it('detects Axios-style auth errors', () => {
    expect(
      isSessionExpiredError({
        response: {
          status: 401,
          data: { error: 'Invalid Firebase ID token' },
        },
      }),
    ).toBe(true)
  })

  it('does not treat unrelated server errors as session expiration', async () => {
    const response = new Response(JSON.stringify({ error: 'Failed to load functions' }), {
      status: 500,
    })

    expect(isSessionExpirationText('Failed to load functions')).toBe(false)
    await expect(isSessionExpiredResponse(response)).resolves.toBe(false)
  })
})
