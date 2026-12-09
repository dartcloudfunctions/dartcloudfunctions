<template>
  <div class="space-y-8 p-6 bg-white rounded-xl mt-14">

    <div class="border-b pb-4">
      <h2 class="text-2xl font-semibold text-gray-900">Users & Roles</h2>
    </div>

    <!-- <section class="space-y-4">
      <div v-if="staticUsers.length > 0" class="flex items-center py-2 border-b border-gray-100">
        <div class="flex items-center space-x-4 w-[35%]"> 
          <img 
            src="https://i.pravatar.cc/50?img=1" 
            alt="Barney Kim" 
            class="w-10 h-10 rounded-full object-cover"
          >
          <div class="text-sm">
            <p class="font-medium text-gray-900">Barney Kim</p>
            <p class="text-gray-500">james@alignrui.com</p>
          </div>
        </div>
        <div class="flex justify-between items-center w-[65%] text-sm pr-4"> 
          <p class="text-gray-900 w-2/12 pl-14">CTO</p> 
          <p class="text-indigo-600 font-medium w-2/12 pl-12">Admin</p> 
          <p class="text-gray-500 w-3/12 pl-8 text-left">May 6, 2024</p>
          <div class="w-1/12"></div>
        </div>
      </div>
    </section> -->

    <section class="space-y-4">
      <div class="flex justify-between items-center">
        <div class="space-y-1">
          <h3 class="text-xl font-semibold text-gray-900">Users List ({{ allUsers.length }})</h3>
          <p class="text-sm text-gray-500">View all your clients information.</p>
        </div>

        <div class="flex space-x-3 items-center">

        <select 
          v-model="selectedTenant"
          @change="onTenantChange"
          class="border border-gray-300 px-3 py-2 rounded-lg text-sm bg-white"
        >
          <option 
            v-for="tenant in tenants" 
            :key="tenant.tenant_id" 
            :value="tenant.tenant_id"
          >
            {{ tenant.tenant_name }} ({{ tenant.role }})
          </option>
        </select>
          <div class="relative">
            <input type="text" placeholder="Search clients..."
              class="pl-10 pr-12 py-2 border border-gray-300 rounded-lg text-sm focus:ring-indigo-500 focus:border-indigo-500 w-64">
            <svg class="w-4 h-4 absolute left-3 top-1/2 transform -translate-y-1/2 text-gray-400" fill="none"
              stroke="currentColor" viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">
              <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2"
                d="M21 21l-6-6m2-5a7 7 0 11-14 0 7 7 0 0114 0z"></path>
            </svg>
            <button
              class="absolute right-2 top-1/2 transform -translate-y-1/2 px-2 py-1 bg-gray-100 border border-gray-300 rounded-md text-gray-600 font-medium text-xs shadow-sm hover:bg-gray-200">
              #1
            </button>
          </div>

          <button 
            @click="handleInviteClick"
            :disabled="!canInviteUsers"
            class="flex items-center space-x-2 px-4 py-2 font-semibold rounded-lg shadow-md transition duration-150"
            :class="canInviteUsers 
              ? 'bg-indigo-600 text-white hover:bg-indigo-700' 
              : 'bg-gray-300 text-gray-500 cursor-not-allowed'"
          >
            <img src="/icons/oauth-plus-icon.png" alt="Add icon" class="w-5 h-5">
            <span>Add new user</span>
          </button>
        </div>
      </div>

      <div class="bg-white border border-gray-200 rounded-lg">
        <table class="min-w-full">
          <thead class="bg-white border-b border-gray-200">
            <tr>
              <th class="pl-4 pr-1 py-3 w-12 text-left">
                <input type="checkbox" class="h-4 w-4 text-indigo-600 border-gray-300 rounded">
              </th>
              <th class="pl-3 pr-6 py-3 w-4/12 text-left text-xs font-medium text-gray-500 uppercase tracking-wider">
                Name <span class="ml-1">↓</span>
              </th>
              <th class="pl-6 pr-4 py-3 w-2/12 text-left text-xs font-medium text-gray-500 uppercase tracking-wider">
                Team <span class="ml-1">↓</span>
              </th>
              <th class="pl-4 pr-4 py-3 w-2/12 text-left text-xs font-medium text-gray-500 uppercase tracking-wider">
                Role <span class="ml-1">↓</span>
              </th>
              <th
                class="pl-4 pr-6 py-3 w-2/12 text-left text-xs font-medium text-gray-500 uppercase tracking-wider whitespace-nowrap">
                Date Added <span class="ml-0.5">↓</span>
              </th>
              <th class="pr-4 pl-0 py-3 w-1/12"></th>
            </tr>
          </thead>
          <tbody class="bg-white divide-y divide-gray-200">
            <tr v-if="loadingUsers">
              <td colspan="6" class="text-center py-6 text-gray-500">
                Loading team members...
              </td>
            </tr>

            <tr v-if="!loadingUsers && allUsers.length === 0">
              <td colspan="6" class="text-center py-10 text-gray-500">
                No users found
              </td>
            </tr>

            <tr v-for="user in allUsers" :key="user.email" class="hover:bg-gray-50">
              <td class="pl-4 pr-1 py-4 whitespace-nowrap">
                <input type="checkbox" class="h-4 w-4 text-indigo-600 border-gray-300 rounded">
              </td>
              <td class="pl-3 pr-6 py-4 whitespace-nowrap">
                <div class="flex items-center space-x-3">
                  <img :src="user.img" :alt="user.name" class="w-8 h-8 rounded-full">
                  <div class="text-sm">
                    <p class="font-medium text-gray-900">{{ user.name }}</p>
                    <p class="text-gray-500">{{ user.email }}</p>
                  </div>
                </div>
              </td>
              <td class="pl-6 pr-4 py-4 whitespace-nowrap text-sm text-gray-900">
                {{ user.team }}
              </td>
              <td class="pl-4 pr-4 py-4 whitespace-nowrap text-sm">

                <!-- Owner (locked, no dropdown) -->
                <span v-if="user.role === 'owner'" class="font-semibold text-purple-600">
                  Owner
                </span>

                <!-- Editable users -->
                <select v-else-if="user.status !== 'pending' && isRoleEditable(user)" v-model="user.role"
                  @change="updateUserRole(user)" class="border border-gray-300 rounded-md px-2 py-1 text-sm">
                  <option v-for="role in editableRoles" :key="role.id" :value="role.id">
                    {{ role.name }}
                  </option>
                </select>

                <!-- Locked (self user) -->
                <span v-else-if="user.status !== 'pending'" class="text-gray-500 font-medium">
                  {{ user.role }}
                </span>

                <!-- Pending -->
                <span v-else class="text-yellow-600 font-medium">
                  Pending
                </span>

              </td>
              <td class="pl-4 pr-6 py-4 whitespace-nowrap text-sm text-gray-500">
                {{ user.dateAdded }}
              </td>
              <td class="pr-4 pl-0 py-4 whitespace-nowrap text-center">
                <div class="relative">
                  <button
                    @click.stop="openMenu = openMenu === user.id ? null : user.id"
                    class="p-2 rounded-md hover:bg-gray-100"
                  >
                    ⋮
                  </button>

                  <div
                    v-if="openMenu === user.id"
                    @click.stop
                    class="absolute right-0 mt-2 w-36 bg-white border rounded-lg shadow-lg z-50 min-w-[140px]"
                  >

                    <!-- Pending -->
                    <template v-if="user.status === 'pending'">
                      <button @click="() => { resendInvite(user.email); openMenu = null }" class="dropdown-item">
                        Resend
                      </button>

                      <button @click="() => { revokeInvite(user.email); openMenu = null }"
                        class="dropdown-item text-red-600">
                        Revoke
                      </button>
                    </template>

                    <!-- Active -->
                    <template v-else>
                      <button v-if="canDeleteUser(user)" @click="() => { deleteUser(user); openMenu = null }" class="dropdown-item text-red-600">
                        Remove
                      </button>
                    </template>

                  </div>
                </div>

              </td>
            </tr>

          </tbody>
        </table>
      </div>
    </section>
  </div>

  <Transition name="fade">
    <div v-if="isInviteModalOpen"
      class="fixed inset-0 z-[999] flex items-center justify-center bg-gray-900 bg-opacity-50"
      @click.self="isInviteModalOpen = false">
      <InviteUserModal 
        :currentUserRole="currentUserRole"
        :selectedTenant="selectedTenant"
        @close="isInviteModalOpen = false"
        @userInvited="addNewUserToDashboard"
      />
    </div>
  </Transition>

  <ConfirmDialog :open="confirmDialog.open" :title="confirmDialog.title" :message="confirmDialog.message"
    confirmText="Confirm"
    :variant="confirmDialog.title.includes('Remove') || confirmDialog.title.includes('Revoke') ? 'danger' : 'primary'"
    @confirm="handleConfirm" @cancel="confirmDialog.open = false" />
</template>

<script setup>
import { ref, defineAsyncComponent, computed, onMounted } from 'vue'
import { getAuth } from "firebase/auth"
import { useApiV1BaseUrl } from '~/composables/useApiBaseUrl'
import ConfirmDialog from '~/components/common/ConfirmDialog.vue'

const openMenu = ref(null)

const currentUserRole = ref(null)

const tenants = ref([])
const selectedTenant = ref(null)

const fetchTenants = async () => {
  try {
    const auth = getAuth()
    const user = auth.currentUser
    const idToken = await user.getIdToken()

    const res = await fetch(`${useApiV1BaseUrl()}/me/tenants`, {
      method: 'GET',
      headers: {
        Authorization: `Bearer ${idToken}`,
      }
    })

    const data = await res.json()

    // ⚠️ depends on API response shape
    tenants.value = data?.data || []

    // set selected tenant
    const savedTenant = localStorage.getItem('selectedTenant')

    if (savedTenant) {
      selectedTenant.value = savedTenant
    } else if (tenants.value.length > 0) {
      selectedTenant.value = tenants.value[0].tenant_id
    }

  } catch (err) {
    console.error("Failed to fetch tenants", err)
  }
}

const onTenantChange = () => {
  localStorage.setItem('selectedTenant', selectedTenant.value)

  fetchTeamMembers()
  fetchPendingInvites()
}

const confirmDialog = ref({
  open: false,
  title: '',
  message: '',
  action: null
})

const openConfirm = ({ title, message, action }) => {
  confirmDialog.value = {
    open: true,
    title,
    message,
    action
  }
}

const handleConfirm = async () => {
  if (confirmDialog.value.action) {
    await confirmDialog.value.action()
  }
  confirmDialog.value.open = false
}

const InviteUserModal = defineAsyncComponent(() => import('./InviteUserModal.vue'))

const isInviteModalOpen = ref(false)

const apiUsers = ref([])
const invitedUsers = ref([])
const loadingUsers = ref(false)

const pendingInvites = ref([])
const missingPublicAppBaseUrlError = 'Missing required public frontend origin'

const roles = ref([])
const editableRoles = computed(() => {
  return roles.value.filter(role => {
    const name = role.name?.toLowerCase()
    const id = role.id?.toLowerCase()
    return name !== 'owner' && id !== 'owner'
  })
})
const loadingRoles = ref(false)

const currentUserUid = ref(null)

const fetchTeamMembers = async () => {
  try {
    if (!selectedTenant.value) return
    loadingUsers.value = true

    const auth = getAuth()

    await new Promise((resolve) => {
      const unsubscribe = auth.onAuthStateChanged((user) => {
        if (user) {
          unsubscribe()
          resolve(user)
        }
      })
    })

    const user = auth.currentUser

    if (!user) {
      throw new Error("User not authenticated")
    }

    const idToken = await user.getIdToken()

    const res = await fetch(`${useApiV1BaseUrl()}/team/members`, {
      method: 'GET',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${idToken}`,
        'X-Tenant-ID': selectedTenant.value,
      }
    })

    const data = await res.json()

    const members = data?.data || []

    apiUsers.value = members.map(member => ({
      id: member.uid,
      uid: member.uid,
      name: member.display_name || 'Unknown',
      email: member.email,
      team: 'Organization',
      role: member.role,
      dateAdded: new Date(member.created_at).toLocaleDateString(),
      status: 'active',
      img: member.photo_url || `https://i.pravatar.cc/50?u=${member.email}`
    }))

    const currentUser = members.find(m => m.uid === currentUserUid.value)
    if (currentUser) {
      currentUserRole.value = currentUser.role
    }

  } catch (error) {
    console.error('Failed to fetch team members', error)
  } finally {
    loadingUsers.value = false
  }
}

const fetchPendingInvites = async () => {
  try {
    if (!selectedTenant.value) return
    const auth = getAuth()
    const user = auth.currentUser

    if (!user) throw new Error("User not authenticated")

    const idToken = await user.getIdToken()

    const res = await fetch(
      `${useApiV1BaseUrl()}/invites/pending`,
      {
        method: 'GET',
        headers: {
          'Content-Type': 'application/json',
          Authorization: `Bearer ${idToken}`,
          'X-Tenant-ID': selectedTenant.value,
        }
      }
    )

    const data = await res.json()

    const invites = data?.data || []

    pendingInvites.value = invites.map(invite => ({
      id: `pending-${invite.email}`,
      name: 'Pending User',
      email: invite.email,
      team: 'Organization',
      role: invite.role,
      dateAdded: new Date(invite.created_at).toLocaleDateString(),
      status: 'pending',
      img: `https://i.pravatar.cc/50?u=${invite.email}`
    }))

  } catch (err) {
    console.error("Failed to fetch pending invites", err)
  }
}

const revokeInvite = (email) => {
  openConfirm({
    title: 'Revoke Invite',
    message: `Revoke invite for ${email}?`,
    action: async () => {
      try {
        if (!selectedTenant.value) return
        const auth = getAuth()
        const user = auth.currentUser
        const idToken = await user.getIdToken()

        await fetch(`${useApiV1BaseUrl()}/invite`, {
          method: 'DELETE',
          headers: {
            'Content-Type': 'application/json',
            Authorization: `Bearer ${idToken}`,
            'X-Tenant-ID': selectedTenant.value,
          },
          body: JSON.stringify({ email })
        })

        pendingInvites.value = pendingInvites.value.filter(
          u => u.email !== email
        )
        alert("Invite revoked successfully")

      } catch (err) {
        alert(err.message || "Something went wrong")
      }
    }
  })
}

const resendInvite = (email) => {
  openConfirm({
    title: 'Resend Invite',
    message: `Resend invite to ${email}?`,
    action: async () => {
      try {
        if (!selectedTenant.value) return
        const auth = getAuth()
        const user = auth.currentUser
        const idToken = await user.getIdToken()

        const res = await fetch(`${useApiV1BaseUrl()}/invite/resend`, {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            Authorization: `Bearer ${idToken}`,
            'X-Tenant-ID': selectedTenant.value,
          },
          body: JSON.stringify({ email })
        })
        if (!res.ok) throw new Error("Failed to resend invite")

        alert("Invite resent successfully")

      } catch (err) {
        alert(err.message || "Failed to resend invite")
      }
    }
  })
}

const updateUserRole = async (user) => {
  if (!['owner', 'admin'].includes(currentUserRole.value)) {
    errorMessage.value = "You don't have permission to invite users"
    return
  }
  try {
    if (!selectedTenant.value) return
    const auth = getAuth()
    const currentUser = auth.currentUser
    const idToken = await currentUser.getIdToken()

    await fetch(
      `${useApiV1BaseUrl()}/users/${user.uid}/role`,
      {
        method: 'PUT',
        headers: {
          'Content-Type': 'application/json',
          Authorization: `Bearer ${idToken}`,
          'X-Tenant-ID': selectedTenant.value,
        },
        body: JSON.stringify({ role: user.role })
      }
    )

    console.log("Role updated")

  } catch (err) {
    console.error("Failed to update role", err)
  }
}

const allUsers = computed(() => {
  return [
    ...(pendingInvites.value || []),
    ...(invitedUsers.value || []),
    ...(apiUsers.value || [])
  ]
})

const canInviteUsers = computed(() => {
  return ['owner', 'admin'].includes(currentUserRole.value)
})

const handleInviteClick = () => {
  if (!canInviteUsers.value) {
    alert("You don't have permission to invite users")
    return
  }

  isInviteModalOpen.value = true
}

const canDeleteUser = (user) => {
  // ❌ cannot delete if no uid (pending/invited users)
  if (!user.uid) return false

  // ❌ cannot delete yourself
  if (user.uid === currentUserUid.value) return false

  // ❌ cannot delete owner
  if (user.role === 'owner') return false

  return true
}

const deleteUser = (user) => {
  openConfirm({
    title: 'Remove Member',
    message: `Are you sure you want to remove ${user.email}?`,
    action: async () => {
      try {
        if (!selectedTenant.value) return
        const auth = getAuth()
        const currentUser = auth.currentUser
        const idToken = await currentUser.getIdToken()

        const res = await fetch(
          `${useApiV1BaseUrl()}/users/${user.uid}`,
          {
            method: 'DELETE',
            headers: {
              Authorization: `Bearer ${idToken}`,
              'X-Tenant-ID': selectedTenant.value,
            }
          }
        )

        if (!res.ok) throw new Error("Failed")

        apiUsers.value = apiUsers.value.filter(
          u => u.uid !== user.uid
        )
        alert("User removed successfully")

      } catch (err) {
        alert(err.message || "Failed to remove user")
      }
    }
  })
}

const fetchRoles = async () => {
  try {
    if (!selectedTenant.value) return
    loadingRoles.value = true

    const auth = getAuth()
    const user = auth.currentUser
    const idToken = await user.getIdToken()

    const res = await fetch(
      `${useApiV1BaseUrl()}/roles`,
      {
        method: 'GET',
        headers: {
          'Content-Type': 'application/json',
          Authorization: `Bearer ${idToken}`,
          'X-Tenant-ID': selectedTenant.value,
        }
      }
    )

    const data = await res.json()

    roles.value = data?.data || []

  } catch (err) {
    console.error("Failed to fetch roles", err)
  } finally {
    loadingRoles.value = false
  }
}

const isRoleEditable = (user) => {
  // ❌ Owner cannot be edited
  if (user.role === 'owner') return false

  // ❌ User cannot edit their own role
  if (user.uid === currentUserUid.value) return false

  // ❌ Only owner/admin can edit roles
  if (!['owner', 'admin'].includes(currentUserRole.value)) return false

  return true
}

const addNewUserToDashboard = (newUser) => {
  fetchPendingInvites()
  invitedUsers.value.unshift(newUser)
  isInviteModalOpen.value = false
}

onMounted(async () => {
  const auth = getAuth()

  await new Promise((resolve) => {
    const unsubscribe = auth.onAuthStateChanged((user) => {
      if (user) {
        currentUserUid.value = user.uid
        unsubscribe()
        resolve()
      }
    })
  })

  await fetchTenants()

  fetchTeamMembers()
  fetchPendingInvites()
  fetchRoles()
})

const handleClickOutside = () => {
  openMenu.value = null
}

onMounted(() => {
  window.addEventListener('click', handleClickOutside)
})

onUnmounted(() => {
  window.removeEventListener('click', handleClickOutside)
})
</script>


<style>
/* Transition styles for the modal overlay */
.fade-enter-active,
.fade-leave-active {
  transition: opacity 0.3s ease;
}

.fade-enter-from,
.fade-leave-to {
  opacity: 0;
}

.dropdown-item {
  @apply block w-full text-left px-4 py-2 text-sm hover:bg-gray-100;
}
</style>
