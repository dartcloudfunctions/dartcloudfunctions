<template>
  <div class="space-y-8">
    <div>
      <div class="flex gap-2">
        <img src="/assets/images/passwordb.png" alt="" class="h-7 w-7" />
        <h2 class="mb-6 text-2xl">Password Settings</h2>
      </div>

      <div class="mb-6 grid grid-cols-12 gap-6">
        <div class="col-span-12 md:col-span-5">
          <p class="text-sm">Password</p>
          <p class="mb-4 text-sm text-gray-500">Manage password access for this account.</p>
        </div>
        <div class="col-span-12 space-y-4 md:col-span-7">
          <div v-if="loadingProviders" class="rounded-[6px] border border-gray-200 bg-gray-50 p-4 text-sm text-gray-500">
            Loading sign-in methods...
          </div>

          <template v-else-if="hasPasswordProvider">
            <label class="flex font-medium">
              Password
              <img src="/assets/images/ionic.png" alt="" class="h-5 w-5" />
            </label>
            <input
              type="password"
              value="************"
              readonly
              class="w-full rounded-[6px] border-gray p-2"
            />
            <button
              type="button"
              :disabled="sendingSetupEmail"
              class="rounded-[6px] border-gray bg-white px-4 py-2 text-sm text-gray-500 hover:bg-gray-100 disabled:cursor-not-allowed disabled:opacity-60"
              @click="sendSetupEmail"
            >
              {{ sendingSetupEmail ? 'Sending...' : 'Send password reset email' }}
            </button>
          </template>

          <template v-else>
            <div class="rounded-[6px] border border-indigo-100 bg-indigo-50 p-4">
              <p class="text-sm font-medium text-gray-800">
                Signed in with {{ signInProviderLabel }}
              </p>
              <p class="mt-1 text-sm text-gray-600">
                This account does not have a password yet. Send a setup email to add password sign-in without changing the connected provider.
              </p>
            </div>
            <button
              type="button"
              :disabled="sendingSetupEmail || !accountEmail"
              class="rounded-[6px] border-gray bg-white px-4 py-2 text-sm text-gray-500 hover:bg-gray-100 disabled:cursor-not-allowed disabled:opacity-60"
              @click="sendSetupEmail"
            >
              {{ sendingSetupEmail ? 'Sending...' : 'Send password setup email' }}
            </button>
          </template>
        </div>
      </div>
    </div>

    <hr class="border-gray-200" />

    <div class="flex items-center justify-between">
      <div>
        <h3 class="font-medium">2-step verification</h3>
        <p class="text-sm text-gray-500">
          Make your account extra secure along with your password
        </p>
      </div>
      <label class="inline-flex cursor-pointer items-center">
        <input type="checkbox" value="" class="peer sr-only" checked />
        <div class="relative h-6 w-11 rounded-full bg-gray-200 after:absolute after:start-[2px] after:top-0.5 after:h-5 after:w-5 after:rounded-full after:border after:border-gray-300 after:bg-white after:transition-all after:content-[''] peer-checked:bg-[#4C25A7] peer-checked:after:translate-x-full peer-checked:after:border-white peer-focus:ring-[#4C25A7]"></div>
      </label>
    </div>

    <hr class="border-gray-200" />

    <div class="flex items-center justify-between">
      <div>
        <h3 class="font-medium">Deactivate my account</h3>
        <p class="text-sm text-gray-500">This will shut down your account.</p>
      </div>
      <button class="rounded-[6px] border border-gray px-4 py-2 text-sm hover:bg-gray-100">
        Deactivate
      </button>
    </div>

    <hr class="border-gray-200" />

    <div class="flex items-center justify-between">
      <div>
        <h3 class="font-medium">Delete account</h3>
        <p class="text-sm text-gray-500">
          This will permanently delete your account.
        </p>
      </div>
      <button class="rounded-[6px] border-gray px-4 py-2 text-sm text-red-600 hover:bg-white">
        Delete
      </button>
    </div>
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
