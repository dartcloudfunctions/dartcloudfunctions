<script setup lang="ts">
import { ref } from "vue";
import { useAdminInvitations } from "@/composables/useAdminInvitations";

interface Props {
  isOpen: boolean;
}

defineProps<Props>();
const emit = defineEmits(["close", "success"]);

const email = ref("");
const role = ref<"admin" | "viewer">("admin");
const loading = ref(false);
const error = ref<string | null>(null);

const { inviteAdmin } = useAdminInvitations();

const handleInvite = async () => {
  if (!email.value.trim()) {
    error.value = "Email is required";
    return;
  }

  try {
    loading.value = true;
    error.value = null;

    const invitation = await inviteAdmin({
      email: email.value,
      role: role.value,
    });

    email.value = "";
    role.value = "admin";

    emit("success", invitation);
    emit("close");
  } catch (err: any) {
    error.value = err?.message || "Something went wrong";
  } finally {
    loading.value = false;
  }
};
</script>

<template>
  <div
    v-if="isOpen"
    class="fixed inset-0 z-50 flex items-center justify-center bg-black/40 backdrop-blur-sm"
  >
    <div class="w-full max-w-md rounded-2xl bg-white shadow-xl p-6 relative">
      <div class="flex justify-between items-center mb-4">
        <h2 class="text-lg font-semibold">
          Invite people to your Dashboard
        </h2>
        <button
          @click="$emit('close')"
          class="text-gray-500 hover:text-gray-700"
        >
          x
        </button>
      </div>

      <p class="text-sm text-gray-500 mb-6">
        We'll email them a link to sign in to the admin dashboard.
      </p>

      <div class="mb-4">
        <label class="block text-sm font-medium mb-1">
          Invite email
        </label>
        <input
          v-model="email"
          type="email"
          placeholder="Enter email..."
          class="w-full rounded-lg border px-3 py-2 text-sm focus:outline-none focus:ring-2 focus:ring-indigo-500"
        />
      </div>

      <div class="mb-6">
        <label class="block text-sm font-medium mb-1">
          Select Role
        </label>
        <select
          v-model="role"
          class="w-full rounded-lg border px-3 py-2 text-sm focus:outline-none focus:ring-2 focus:ring-indigo-500"
        >
          <option value="admin">Admin</option>
          <option value="viewer">Viewer</option>
        </select>
      </div>

      <div
        v-if="error"
        class="mb-4 text-sm text-red-500 bg-red-50 p-2 rounded"
      >
        {{ error }}
      </div>

      <div class="flex justify-between gap-4">
        <button
          @click="$emit('close')"
          class="flex-1 rounded-lg bg-gray-100 py-2 text-sm font-medium hover:bg-gray-200"
        >
          Cancel
        </button>

        <button
          @click="handleInvite"
          :disabled="loading"
          class="flex-1 rounded-lg bg-indigo-600 text-white py-2 text-sm font-medium hover:bg-indigo-700 disabled:opacity-50"
        >
          {{ loading ? "Sending..." : "Invite" }}
        </button>
      </div>
    </div>
  </div>
</template>
