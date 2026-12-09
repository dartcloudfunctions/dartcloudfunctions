/* global fetch, localStorage */
import { ref } from 'vue'
import { useApiBaseUrl } from '~/composables/useApiBaseUrl'
import { getTenantRequestHeaders } from '~/composables/useTenantOrganization'

export const useBucketIntegration = () => {
  const API_URL = useApiBaseUrl()

  const bucketName = ref('')
  const isChecking = ref(false)
  const isSaving = ref(false)
  const error = ref('')
  const isValid = ref(false)

  const getAuthToken = () => {
    const token = localStorage.getItem('idToken')?.trim() || ''
    return token.replace(/^Bearer\s+/i, '')
  }

  const getAuthHeader = () => {
    const token = getAuthToken()
    if (!token) return null
    return `Bearer ${token}`
  }

  const getTenantHeaders = () => {
    const token = getAuthToken()
    return token ? getTenantRequestHeaders(token) : null
  }

  const getStorageLabel = (provider) => {
    return provider === 'azure' ? 'Container' : 'Bucket'
  }

  // ✅ CHECK BUCKET (GENERIC)
  const bucketValidateRequest = (
    projectId,
    provider,
    normalizedBucketName,
    tenantHeaders,
    options = {}
  ) => {
    if (provider === 'aws') {
      return fetch(
        `${API_URL}/api/v1/projects/${projectId}/integrations/aws/bucket/validate`,
        {
          method: 'POST',
          headers: tenantHeaders,
          body: JSON.stringify({
            bucketName: normalizedBucketName,
            ...options
          })
        }
      )
    }

    return fetch(
      `${API_URL}/api/v1/projects/${projectId}/integrations/${provider}/bucket/check?bucketName=${encodeURIComponent(normalizedBucketName)}`,
      {
        method: 'GET',
        headers: tenantHeaders
      }
    )
  }

  const bucketSavePath = (provider) => (
    provider === 'aws' ? 'save' : 'config'
  )

  const checkBucket = async (projectId, provider, options = {}) => {
    error.value = ''
    isValid.value = false
    const normalizedBucketName = bucketName.value.trim()

    const authHeader = getAuthHeader()
    if (!authHeader) {
      error.value = 'Authorization missing'
      return
    }
    const tenantHeaders = getTenantHeaders()

    if (!normalizedBucketName) {
      error.value = `${getStorageLabel(provider)} name is required`
      return
    }

    isChecking.value = true

    try {
      const res = await bucketValidateRequest(
        projectId,
        provider,
        normalizedBucketName,
        tenantHeaders,
        options
      )

      const data = await res.json()

      if (!res.ok || data.success === false) {
        throw new Error(data.error || data.message || 'Bucket validation failed')
      }

      const check = data?.check

      // ✅ REAL VALIDATION (IMPORTANT)
      if (check?.exists === true && check?.accessible === true) {
        isValid.value = true
      } else {
        isValid.value = false
        const storageLabel = getStorageLabel(provider)

        error.value =
          check?.exists === false
            ? `${storageLabel} does not exist, please create it first`
            : provider === 'azure'
              ? 'Container is not accessible (check Azure RBAC permissions)'
              : 'Bucket is not accessible (check the configured IAM permissions)'
      }

    } catch (err) {
      error.value = err.message
    } finally {
      isChecking.value = false
    }
  }

  // ✅ SAVE BUCKET (GENERIC)
  const saveBucket = async (projectId, provider, options = {}) => {
    error.value = ''

    const authHeader = getAuthHeader()
    if (!authHeader) {
      error.value = 'Authorization missing'
      return false
    }
    const tenantHeaders = getTenantHeaders()

    isSaving.value = true

    try {
      const res = await fetch(
        `${API_URL}/api/v1/projects/${projectId}/integrations/${provider}/bucket/${bucketSavePath(provider)}`,
        {
          method: 'POST',
          headers: tenantHeaders,
          body: JSON.stringify({
            bucketName: bucketName.value.trim(),
            ...options
          })
        }
      )

      const data = await res.json()

      if (!res.ok) {
        throw new Error(data.error || data.message || 'Failed to save bucket')
      }

      return true

    } catch (err) {
      error.value = err.message
      return false
    } finally {
      isSaving.value = false
    }
  }

  return {
    bucketName,
    isChecking,
    isSaving,
    error,
    isValid,
    checkBucket,
    saveBucket
  }
}
