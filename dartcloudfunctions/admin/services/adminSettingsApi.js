import adminApi from './adminApi'

export const getUserSettings = (userId) => {
  return adminApi.get(`/api/v1/admin/settings/${userId}`)
}
