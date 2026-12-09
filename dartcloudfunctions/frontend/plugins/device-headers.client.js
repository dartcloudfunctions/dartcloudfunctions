import { getDeviceHeaders } from '~/utils/deviceInfo'

export default defineNuxtPlugin((nuxtApp) => {
  const api = nuxtApp.$api

  if (!api) return

  api.interceptors.request.use((config) => {
    const deviceHeaders = getDeviceHeaders()
    Object.assign(config.headers, deviceHeaders)
    return config
  })
})