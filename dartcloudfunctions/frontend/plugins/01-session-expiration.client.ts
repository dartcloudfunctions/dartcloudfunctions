import { defineNuxtPlugin } from '#app'
import {
  isSessionExpiredError,
  isSessionExpiredResponse,
} from '~/utils/sessionExpiration'
import { useSessionExpiration } from '~/composables/useSessionExpiration'
import { isSuiteApiRequest } from '~/utils/suiteWorkspace'

declare global {
  interface Window {
    __dcfSessionFetchWrapped?: boolean
  }
}

function hasBearerHeader(headers: HeadersInit | undefined): boolean {
  if (!headers) return false

  const normalized = new Headers(headers)
  return normalized.get('Authorization')?.trim().toLowerCase().startsWith('bearer ') ?? false
}

function requestHasBearerToken(input: RequestInfo | URL, init?: RequestInit): boolean {
  if (hasBearerHeader(init?.headers)) {
    return true
  }

  if (typeof Request !== 'undefined' && input instanceof Request) {
    return hasBearerHeader(input.headers)
  }

  return false
}

export default defineNuxtPlugin(() => {
  if (window.__dcfSessionFetchWrapped) return

  const { triggerSessionExpired } = useSessionExpiration()
  const originalFetch = window.fetch.bind(window)
  const apiBase = String(useRuntimeConfig().public.apiBaseUrl)

  window.fetch = async (input: RequestInfo | URL, init?: RequestInit) => {
    try {
      const response = await originalFetch(input, init)

      if (
        !isSuiteApiRequest(input, apiBase) &&
        await isSessionExpiredResponse(response, {
          treatAuthStatusAsSessionExpired: requestHasBearerToken(input, init),
        })
      ) {
        triggerSessionExpired()
      }

      return response
    } catch (error) {
      if (!isSuiteApiRequest(input, apiBase) && isSessionExpiredError(error)) {
        triggerSessionExpired()
      }

      throw error
    }
  }

  window.__dcfSessionFetchWrapped = true
})
