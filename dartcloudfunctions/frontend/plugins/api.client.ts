import { defineNuxtPlugin } from '#app'
import axios from 'axios'
import { getAuth } from 'firebase/auth'
import { getDeviceHeaders } from '~/utils/deviceInfo' // Import the utility from the other plugin
import { useApiV1BaseUrl } from '~/composables/useApiBaseUrl'
import { getPreferredTenantId } from '~/utils/tenantAuthContext'
import {
  isSessionExpiredAxiosResponse,
  isSessionExpiredError,
} from '~/utils/sessionExpiration'
import { useSessionExpiration } from '~/composables/useSessionExpiration'

export default defineNuxtPlugin(async () => {
  const { triggerSessionExpired } = useSessionExpiration()
  const api = axios.create({
    baseURL: useApiV1BaseUrl(),
    headers: {
      'Content-Type': 'application/json'
    }
  })

  api.interceptors.request.use(async (config) => {
    // 1. Attach Device Headers (from device-headers.client.js)
    const deviceHeaders = getDeviceHeaders()
    Object.assign(config.headers, deviceHeaders)

    // 2. Attach Firebase Auth Token (from your current api.client.ts)
    const auth = getAuth()
    const user = auth.currentUser

    if (user) {
      const token = await user.getIdToken().catch((error) => {
        if (isSessionExpiredError(error)) {
          triggerSessionExpired()
        }

        throw error
      })
      config.headers.Authorization = `Bearer ${token}`
    }

    const preferredTenantId = getPreferredTenantId()
    if (preferredTenantId) {
      config.headers['X-Tenant-ID'] = preferredTenantId
    }

    return config
  })

  api.interceptors.response.use(
    async (response) => {
      if (await isSessionExpiredAxiosResponse(response)) {
        triggerSessionExpired()
      }

      return response
    },
    (error) => {
      if (isSessionExpiredError(error)) {
        triggerSessionExpired()
      }

      return Promise.reject(error)
    },
  )

  return {
    provide: {
      api
    }
  }
})
