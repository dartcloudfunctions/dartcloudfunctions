import { ref, onMounted } from 'vue'
import adminApi from '@/services/adminApi'
import { updateUserStatus } from '@/services/adminUsersApi'

export function useAdminUsers() {
  const users = ref([])
  const loadingUsers = ref(false)
  const usersError = ref(null)

  const fetchUsers = async () => {
    try {
      loadingUsers.value = true
      usersError.value = null

      const res = await adminApi.get('/api/v1/admin/users')

      // 🔥 CRITICAL FIX: use backend userId, not numeric id
      users.value = (res.data?.data || []).map(u => ({
        ...u,
        uid: u.uid,          // firebase / sso uid
        active: u.is_active // backend flag
      }))



    } catch (err) {
      usersError.value = err.response?.data?.message || 'Failed to load users'
    } finally {
      loadingUsers.value = false
    }
  }

  const updateUserRole = async (uid, role) => {
    console.log('CALLING ROLE API:', uid, role)
    try {
      await adminApi.patch(`/api/v1/admin/users/${uid}/role`, { role })

      // update local state
      const user = users.value.find(u => u.uid === uid)
      if (user) user.role = role
    } catch (err) {
      console.error('Update role failed:', err)
      throw err
    }
  }


  const toggleUserStatus = async (user) => {
    try {
      console.log('TOGGLING UID:', user.uid)

      const newStatus = !user.active
      await updateUserStatus(user.uid, newStatus) // 🔥 USE UID
      user.active = newStatus
    } catch (err) {
      console.error('Failed to update user status:', err)
    }
  }





  onMounted(fetchUsers)

  return {
    users,
    loadingUsers,
    usersError,
    fetchUsers,
    updateUserRole,
    toggleUserStatus,
  }
}
