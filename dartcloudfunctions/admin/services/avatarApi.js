import axios from 'axios'
import { useApiBaseUrl } from '../composables/useApiBaseUrl'

const avatarApi = axios.create({
  baseURL: ''
})

avatarApi.interceptors.request.use((config) => {
  config.baseURL = useApiBaseUrl()
  const token = localStorage.getItem('idToken')
  if (token) {
    config.headers.Authorization = `Bearer ${token}`
  }
  return config
})

export default avatarApi
