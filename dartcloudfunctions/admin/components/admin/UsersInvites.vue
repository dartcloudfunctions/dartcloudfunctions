<script setup lang="ts">
import { computed, onMounted, ref } from "vue";
import InviteAdminModal from "@/components/admin/InviteAdminModal.vue";
import { useAdminInvitations } from "@/composables/useAdminInvitations";
import { useAdmins } from "@/composables/useAdmins";

interface AdminInvitation {
  id?: string;
  email?: string;
  role?: string;
  invitedBy?: string;
  expiresAt?: string;
  createdAt?: string;
}

interface Admin {
  userId: string;
  email: string;
  role: string;
  isActive: boolean;
}

const admins = ref<Admin[]>([]);
const adminLoading = ref(false);
const adminActionId = ref<string | null>(null);

const { fetchAdmins, updateAdminRole, deactivateAdmin, activateAdmin } = useAdmins();

const showModal = ref(false);
const invitations = ref<AdminInvitation[]>([]);
const loading = ref(false);
const actionEmail = ref<string | null>(null);
const error = ref<string | null>(null);
const success = ref<string | null>(null);

const {
  fetchPendingInvitations,
  resendInvitation,
  revokeInvitation,
} = useAdminInvitations();

const hasInvitations = computed(() => invitations.value.length > 0);

const loadAdmins = async () => {
  try {
    adminLoading.value = true;
    admins.value = await fetchAdmins();
  } catch (err: any) {
    error.value = err?.message || "Failed to load admins";
  } finally {
    adminLoading.value = false;
  }
};
//
const handleRoleChange = async (admin: Admin, newRole: string) => {
  try {
    adminActionId.value = admin.userId;
    error.value = null;
    success.value = null;

    await updateAdminRole(admin.userId, newRole);

    success.value = "Role updated successfully";
    clearMessages();
    await loadAdmins();
  } catch (err: any) {
    error.value = err?.message || "Failed to update role";
  } finally {
    adminActionId.value = null;
  }
};

const handleRoleChangeEvent = (admin: Admin, event: Event) => {
  const target = event.target as HTMLSelectElement
  handleRoleChange(admin, target.value)
}

const handleToggleStatus = async (admin: Admin) => {
  try {
    adminActionId.value = admin.userId;
    error.value = null;
    success.value = null;

    if (admin.isActive) {
      await deactivateAdmin(admin.userId);
    } else {
      await activateAdmin(admin.userId);
    }

    success.value = "Admin status updated";
    clearMessages();
    await loadAdmins();
  } catch (err: any) {
    error.value = err?.message || "Failed to update status";
  } finally {
    adminActionId.value = null;
  }
};

const loadInvitations = async () => {
  try {
    loading.value = true;
    error.value = null;
    invitations.value = await fetchPendingInvitations();
  } catch (err: any) {
    error.value = err?.message || "Failed to load pending invitations";
  } finally {
    loading.value = false;
  }
};

const handleSuccess = async () => {
  success.value = "Admin invitation sent.";
  await loadInvitations();
};

const handleResend = async (invite: AdminInvitation) => {
  if (!invite.email) return;

  try {
    actionEmail.value = invite.email;
    error.value = null;
    success.value = null;
    await resendInvitation(invite.email);
    success.value = `Invitation resent to ${invite.email}.`;
    clearMessages();
    await loadInvitations();
  } catch (err: any) {
    error.value = err?.message || "Failed to resend invitation";
  } finally {
    actionEmail.value = null;
  }
};

const handleRevoke = async (invite: AdminInvitation) => {
  if (!invite.email) return;

  const confirmed = confirm(`Revoke invitation for ${invite.email}?`);
  if (!confirmed) return;

  try {
    actionEmail.value = invite.email;
    error.value = null;
    success.value = null;

    await revokeInvitation(invite.email);

    success.value = `Invitation revoked for ${invite.email}.`;
    clearMessages();
    await loadInvitations();
  } catch (err: any) {
    error.value = err?.message || "Failed to revoke invitation";
  } finally {
    actionEmail.value = null;
  }
};

const formatDate = (value?: string) => {
  if (!value) return "N/A";
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return value;
  return new Intl.DateTimeFormat("en", {
    month: "short",
    day: "numeric",
    year: "numeric",
  }).format(date);
};

const clearMessages = () => {
  setTimeout(() => {
    success.value = null;
    error.value = null;
  }, 3000);
};

onMounted(() => {
  loadInvitations();
  loadAdmins();
});
</script>

<template>
  <div class="p-24">
    <section class="mb-4">
      <div class="flex justify-end my-6">
        <button @click="showModal = true" class="flex items-center gap-2 px-4 py-2 bg-[#42489E] text-white rounded-lg">
          <span class="pr-1 text-lg leading-none">+</span>
          <span>Add New Admin</span>
        </button>
        <InviteAdminModal :isOpen="showModal" @close="showModal = false" @success="handleSuccess" />
      </div>
      <div class="flex items-center gap-4 pb-2 border-b border-gray-300">
        <h2 class="text-xl font-semibold flex items-center gap-2">
          <span>Pending Invitations</span>
        </h2>
      </div>
      <p class="mt-2 text-sm text-gray-500">
        Invite internal operators and manage pending dashboard access.
      </p>
    </section>

    <div v-if="success" class="mb-4 rounded-lg bg-green-50 p-3 text-sm text-green-700">
      {{ success }}
    </div>

    <div v-if="error" class="mb-4 rounded-lg bg-red-50 p-3 text-sm text-red-700">
      {{ error }}
    </div>

    <div class="bg-white shadow-md rounded-lg p-6 overflow-auto min-w-full">
      <div class="grid grid-cols-5 gap-6 mb-4 p-4 text-sm text-gray-500 bg-gray-100 rounded-lg">
        <span class="font-semibold">Email</span>
        <span class="font-semibold">Role</span>
        <span class="font-semibold">Sent</span>
        <span class="font-semibold">Expires</span>
        <span class="font-semibold">Actions</span>
      </div>

      <div v-if="loading" class="p-6 text-center text-gray-500">
        Loading pending invitations...
      </div>

      <div v-else-if="!hasInvitations" class="p-6 text-center text-gray-500">
        No pending admin invitations.
      </div>

      <div v-else v-for="invite in invitations" :key="invite.id || invite.email"
        class="grid grid-cols-5 gap-6 p-4 mb-4 items-center border-b border-gray-100">
        <div class="font-medium text-blue-500">
          {{ invite.email }}
        </div>
        <div class="capitalize">
          {{ invite.role || "viewer" }}
        </div>
        <div>
          {{ formatDate(invite.createdAt) }}
        </div>
        <div>
          {{ formatDate(invite.expiresAt) }}
        </div>
        <div class="flex gap-2">
          <button class="px-3 py-2 rounded-lg border border-gray-300 text-sm" :disabled="actionEmail === invite.email"
            @click="handleResend(invite)">
            {{ actionEmail === invite.email ? "Sending..." : "Resend" }}
          </button>

          <button class="px-3 py-2 rounded-lg border border-red-200 text-sm text-red-600"
            :disabled="actionEmail === invite.email" @click="handleRevoke(invite)">
            {{ actionEmail === invite.email ? "Revoking..." : "Revoke" }}
          </button>
        </div>
      </div>
    </div>

    <div class="mt-12">
      <div class="flex items-center gap-4 pb-2 border-b border-gray-300 mb-4">
        <h2 class="text-xl font-semibold">System Admins</h2>
      </div>

      <p class="text-sm text-gray-500 mb-4">
        Users who have accepted the invite and have dashboard access.
      </p>

      <div v-if="adminLoading" class="p-6 text-center text-gray-500">
        Loading admins...
      </div>

      <div v-else-if="admins.length === 0" class="p-6 text-center text-gray-500">
        No admins found.
      </div>

      <div v-else class="bg-white shadow-md rounded-lg p-6">
        <div v-for="admin in admins" :key="admin.userId"
          class="grid grid-cols-5 gap-6 p-4 mb-4 items-center border-b border-gray-100">
          <!-- Email -->
          <div class="font-medium text-blue-500">
            {{ admin.email }}
          </div>

          <!-- Role -->
          <div class="capitalize">
            {{ admin.role }}
          </div>

          <!-- Status -->
          <div>
            <span :class="admin.isActive ? 'text-green-600' : 'text-red-500'">
              {{ admin.isActive ? "Active" : "Inactive" }}
            </span>
          </div>

          <!-- Placeholder -->
          <div>—</div>

          <!-- Actions -->
          <!-- Actions -->
          <div class="flex gap-2" v-if="admin.role !== 'super_user'">
            <!-- Role change -->
            <select :value="admin.role" :disabled="adminActionId === admin.userId"
              @change="handleRoleChangeEvent(admin, $event)" class="px-2 py-1 border rounded text-sm">
              <option value="admin">Admin</option>
              <option value="viewer">Viewer</option>
            </select>

            <!-- Activate / Deactivate -->
            <button @click="handleToggleStatus(admin)" :disabled="adminActionId === admin.userId"
              class="px-3 py-1 border rounded text-sm">
              {{
                adminActionId === admin.userId
                  ? "Updating..."
                  : admin.isActive
                    ? "Deactivate"
                    : "Activate"
              }}
            </button>
          </div>

          <!-- Optional: show label instead -->
          <div v-else class="text-sm text-gray-400 italic">
            Protected
          </div>
        </div>
      </div>
    </div>
  </div>




</template>
