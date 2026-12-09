import axios from 'axios'
import { useApiBaseUrl } from '~/composables/useApiBaseUrl'

const adminApi = axios.create({
  baseURL: useApiBaseUrl(),
})

// 🔐 Attach admin token
import { getAuth } from 'firebase/auth'

adminApi.interceptors.request.use(async (config) => {
  const auth = getAuth()
  const user = auth.currentUser

  if (user) {
    const token = await user.getIdToken()
    config.headers.Authorization = `Bearer ${token}`
  }

  return config
})



// 🚫 DO NOT redirect here
adminApi.interceptors.response.use(
  (response) => response,
  (error) => Promise.reject(error)
)

export const updateUserPreferences = (userId, preferences) => {
  return adminApi.patch(`/api/v1/admin/settings/${userId}/preferences`, {
    preferences
  })
}


export default adminApi
