import { ref } from 'vue'
import adminApi from '@/services/adminApi'

export function useAdminSettings() {
  const settings = ref(null)
  const loadingSettings = ref(false)
  const settingsError = ref(null)

  const fetchUserSettings = async (userId) => {
    try {
      loadingSettings.value = true
      settingsError.value = null

      const res = await adminApi.get(`/api/v1/admin/settings/${userId}`)
      settings.value = res.data.data.general
    } catch (err) {
      console.error('Fetch settings failed:', err)
      settingsError.value =
        err.response?.data?.message || 'Failed to load settings'
    } finally {
      loadingSettings.value = false
    }
  }

  // update general settings
  const updateGeneralSettings = async (adminId, payload) => {
    const res = await adminApi.patch(
      `/api/v1/admin/settings/${adminId}/general`,
      {
        display_name: payload.display_name,
        email: payload.email,
        phone: payload.phone,
        language: payload.language
      }
    )

    return res.data
  }

  return {
    settings,
    loadingSettings,
    settingsError,
    fetchUserSettings,
    updateGeneralSettings,
  }
}
