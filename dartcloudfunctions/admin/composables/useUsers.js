import { ref } from 'vue'
import adminApi from '@/services/adminApi'

export function useUsers() {
  const users = ref([])
  const selectedUser = ref(null)

  const loadingUsers = ref(false)
  const loadingUserDetails = ref(false)
  const usersError = ref(null)
  const userDetailsError = ref(null)

  //  GET list users
  const fetchUsers = async () => {
    try {
      loadingUsers.value = true
      usersError.value = null

      const res = await adminApi.get('/api/v1/admin/users')
      users.value = res.data.data || []
    } catch (err) {
      usersError.value = 'Failed to load users'
    } finally {
      loadingUsers.value = false
    }
  }

  //  GET user by ID
  const fetchUserById = async (id) => {
    if (!id) return

    try {
      loadingUserDetails.value = true
      userDetailsError.value = null

      const res = await adminApi.get(`/api/v1/admin/users/${id}`)

      const u = res.data.data

      selectedUser.value = {
        ...u,
        id: u.id,                // numeric DB id
        uid: u.uid || u.user_uid // firebase / sso uid
      }

    } catch (err) {
      userDetailsError.value = 'Failed to load user details'
    } finally {
      loadingUserDetails.value = false
    }
  }



  return {
    users,
    selectedUser,
    loadingUsers,
    loadingUserDetails,
    usersError,
    userDetailsError,
    fetchUsers,
    fetchUserById,
  }
}
