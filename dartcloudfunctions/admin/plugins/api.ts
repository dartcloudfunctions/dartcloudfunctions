import { useApiBaseUrl } from '~/composables/useApiBaseUrl'

export default defineNuxtPlugin((nuxtApp) => {
  const api = async (url: string, options: any = {}) => {
    const { startLoading, stopLoading } = useLoading()
    const { clearSession } = useAdminSession()
    startLoading()

    try {
      const baseURL = useApiBaseUrl()

      const getAccessToken = () =>
        useCookie('auth_token')?.value || localStorage.getItem('auth_token')

      options.headers = {
        ...(options.headers || {}),
        Authorization: getAccessToken() ? `Bearer ${getAccessToken()}` : '',
        'Content-Type': 'application/json',
      }

      options.credentials = 'include'

      const attemptRequest = async () =>
        await $fetch(`${baseURL}${url}`, {
          ...options,
        })

      try {
        return await attemptRequest()
      } catch (error: any) {
        if (error?.response?.status === 401 && nuxtApp.$firebaseAuth?.currentUser) {
          try {
            const refreshedToken = await nuxtApp.$firebaseAuth.currentUser.getIdToken(true)

            if (!refreshedToken) {
              throw new Error('Token refresh failed: No token returned')
            }

            useCookie('auth_token', {
              path: '/',
              maxAge: 60 * 60,
            }).value = refreshedToken

            localStorage.setItem('auth_token', refreshedToken)
            options.headers.Authorization = `Bearer ${refreshedToken}`
            return await attemptRequest()
          } catch (refreshError) {
            clearSession()
            throw refreshError
          }
        }

        throw error
      }
    } finally {
      stopLoading()
    }
  }

  nuxtApp.provide('api', api)
})
