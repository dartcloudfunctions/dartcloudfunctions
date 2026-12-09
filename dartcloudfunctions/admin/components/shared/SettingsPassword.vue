<template>
  <div class="space-y-8 p-4 md:p-8">
    <section>
      <h2 class="flex items-center gap-2 text-xl font-semibold">
        Password Settings
      </h2>

      <div class="mt-4 flex flex-col justify-between gap-4 md:flex-row md:items-center">
        <div>
          <p v-if="loadingProviders" class="text-sm text-gray-500">
            Loading sign-in methods...
          </p>
          <template v-else-if="hasPasswordProvider">
            <p class="text-sm font-medium text-gray-800">
              Email/password sign-in is enabled.
            </p>
            <p class="text-sm text-gray-500">
              Send a reset email when you need to change the password.
            </p>
          </template>
          <template v-else>
            <p class="text-sm font-medium text-gray-800">
              Signed in with {{ signInProviderLabel }}
            </p>
            <p class="text-sm text-gray-500">
              Send a setup email to add password sign-in to this account.
            </p>
          </template>
        </div>

        <button
          type="button"
          :disabled="sendingSetupEmail || !accountEmail"
          class="rounded border border-gray-300 px-4 py-2 hover:bg-gray-50 disabled:cursor-not-allowed disabled:opacity-60"
          @click="sendSetupEmail"
        >
          {{ sendingSetupEmail ? 'Sending...' : hasPasswordProvider ? 'Send Reset Email' : 'Send Setup Email' }}
        </button>
      </div>
    </section>

    <hr />

    <section>
      <div class="flex flex-col justify-between gap-4 pt-4 md:flex-row md:items-center">
        <div>
          <h3 class="text-lg font-medium">2-Step Verification</h3>
          <p class="text-sm text-gray-500">Extra security for your account</p>
        </div>
      </div>
    </section>

    <hr />

    <section>
      <div class="flex flex-col justify-between gap-4 pb-2 md:flex-row md:items-center">
        <div>
          <h3 class="text-lg font-medium">Deactivate my account</h3>
          <p class="text-sm text-gray-500">You can reactivate anytime.</p>
        </div>

        <button class="rounded border border-yellow-700 px-4 py-2 text-yellow-700 hover:bg-yellow-100">
          Deactivate
        </button>
      </div>
    </section>

    <hr />

    <section>
      <div class="flex flex-col justify-between gap-4 md:flex-row md:items-center">
        <div>
          <h3 class="text-lg font-medium">Delete account</h3>
          <p class="text-sm text-gray-500">
            Your account will be permanently deleted.
          </p>
        </div>

        <button class="rounded border border-red-400 px-4 py-2 text-red-500 hover:bg-red-50">
          Delete
        </button>
      </div>
    </section>
  </div>
</template>

<script setup lang="ts">
import { ref } from 'vue'
import { useToast } from 'vue-toastification'

const toast = useToast()
const {
  accountEmail,
  hasPasswordProvider,
  loadingProviders,
  sendPasswordSetupEmail,
  signInProviderLabel,
} = usePasswordProvider()
const sendingSetupEmail = ref(false)

const sendSetupEmail = async () => {
  sendingSetupEmail.value = true

  try {
    await sendPasswordSetupEmail()
    toast.success('Password setup email sent.')
  } catch (error: any) {
    toast.error(error?.message || 'Unable to send password setup email.')
  } finally {
    sendingSetupEmail.value = false
  }
}
</script>
