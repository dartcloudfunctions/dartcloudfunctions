import adminApi from './adminApi'

// PATCH /users/{uid}/status
export const updateUserStatus = (uid, active) => {
  return adminApi.patch(`/api/v1/admin/users/${uid}/status`, {
    isActive: active,
  })
}
