<script setup>
import { ref, onMounted } from 'vue';
import adminApi, { updateUserPreferences } from '@/services/adminApi'
import { useApiBaseUrl } from '~/composables/useApiBaseUrl';


// --- Configuration ---
const API_BASE_URL = useApiBaseUrl();
const {
  accountEmail,
  hasPasswordProvider,
  loadingProviders,
  sendPasswordSetupEmail,
  signInProviderLabel,
} = usePasswordProvider()

// --- State ---
const loading = ref(false);
const sendingSetupEmail = ref(false)
const twoFactorEnabled = ref(true)
const userId = ref(null)


// --- Actions ---

const resolveUserId = async () => {
  const token = localStorage.getItem('idToken')
  const payload = JSON.parse(atob(token.split('.')[1]))
  const firebaseUid = payload.user_id

  const res = await adminApi.get('/api/v1/admin/users')
  const me = res.data.data.find(u => u.uid === firebaseUid)
  userId.value = me.id
}
const loadMyPreferences = async () => {
  const res = await adminApi.get(`/api/v1/admin/users/${userId.value}`)
  twoFactorEnabled.value = res.data.data.preferences.two_factor_enabled
}



// 1. SEND PASSWORD SETUP/RESET EMAIL
const sendSetupEmail = async () => {
  sendingSetupEmail.value = true
  try {
    await sendPasswordSetupEmail()
    alert('Password setup email sent.')
  } catch (error) {
    console.error('Error sending password setup email:', error)
    alert(error?.message || 'Failed to send password setup email.')
  } finally {
    sendingSetupEmail.value = false
  }
}

// 2. DEACTIVATE ACCOUNT
const deactivateAccount = async () => {
  if(!confirm("Are you sure you want to deactivate your account?")) return;
  loading.value = true;
  const token = localStorage.getItem('idToken');

  try {
    await axios.post(`${API_BASE_URL}/api/v1/me/deactivate`, {}, {
      headers: { 'Authorization': `Bearer ${token}` }
    });
    alert('User deactivated successfully.');
  } catch (error) {
    console.error('Error deactivating account:', error);
    alert('Failed to deactivate account.');
  } finally {
    loading.value = false;
  }
};

// 3. DELETE ACCOUNT
const deleteAccount = async () => {
  if(!confirm("WARNING: This will permanently delete your account. Are you sure?")) return;
  loading.value = true;
  const token = localStorage.getItem('idToken');

  try {
    await axios.delete(`${API_BASE_URL}/api/v1/me`, {
      headers: { 'Authorization': `Bearer ${token}` }
    });
    alert('Account deleted.');
    window.location.href = '/'; 
  } catch (error) {
    console.error('Error deleting account:', error);
    const msg = error.response?.data?.error || 'Failed to delete account.';
    alert(msg);
  } finally {
    loading.value = false;
  }
};


const updateSecurity = async () => {
  loading.value = true
  try {
    await updateUserPreferences(userId.value, {
      two_factor_enabled: twoFactorEnabled.value
    })
  } finally {
    loading.value = false
  }
}

// Initial Load
onMounted(async () => {
  await resolveUserId()
  await loadMyPreferences()
})

</script>

<template>
  <div class="pt-8">
    <h2 class="text-xl font-semibold text-gray-800 mb-8 flex items-center space-x-2">
      <svg class="w-6 h-6 text-gray-500" fill="none" stroke="currentColor" viewBox="0 0 24 24">
        <path stroke-linecap="round" stroke-linejoin="round" stroke-width="1.5" d="M12 15v2m-6 4h12a2 2 0 002-2v-6a2 2 0 00-2-2H6a2 2 0 00-2 2v6a2 2 0 002 2zm10-10V7a4 4 0 00-8 0v4h8z"></path>
      </svg>
      <span>Password Settings</span>
    </h2>
    
    <div class="divide-y divide-gray-200">
      
      <!-- PASSWORD ACCESS -->
      <div class="py-6 flex">
        <div class="w-1/3 pr-8 space-y-1 pt-1">
          <h3 class="text-sm font-medium text-gray-700">Password</h3>
          <p class="text-sm text-gray-500">Manage password access for this account</p>
        </div>
        <div class="w-2/3 space-y-4">
          <div v-if="loadingProviders" class="rounded-md border border-gray-200 bg-gray-50 p-4 text-sm text-gray-500">
            Loading sign-in methods...
          </div>

          <template v-else-if="hasPasswordProvider">
            <div>
              <label for="current-password" class="block text-sm font-medium text-gray-700">
                Password
              </label>
              <input
                id="current-password"
                type="password"
                value="************"
                readonly
                class="mt-1 flex-grow rounded-md border border-gray-300 p-2.5 shadow-sm sm:text-sm"
              />
            </div>
          </template>

          <template v-else>
            <div class="rounded-md border border-indigo-100 bg-indigo-50 p-4">
              <p class="text-sm font-medium text-gray-800">
                Signed in with {{ signInProviderLabel }}
              </p>
              <p class="mt-1 text-sm text-gray-600">
                This account does not have a password yet. Send a setup email to add password sign-in without changing the connected provider.
              </p>
            </div>
          </template>

          <button 
            @click="sendSetupEmail"
            :disabled="sendingSetupEmail || !accountEmail"
            class="px-4 py-2 text-sm font-medium text-gray-700 bg-gray-100 border border-gray-300 rounded-lg hover:bg-gray-200 transition disabled:opacity-50">
            {{ sendingSetupEmail ? 'Sending...' : hasPasswordProvider ? 'Send password reset email' : 'Send password setup email' }}
          </button>
        </div>
      </div>

      <!-- 2-STEP VERIFICATION -->
      <div class="py-6 flex items-center justify-between">
        <div>
          <h3 class="text-sm font-medium text-gray-700">2-step verification</h3>
          <p class="text-sm text-gray-500">Make your account extra secure along with your password</p>
        </div>
        <label class="relative inline-flex items-center cursor-pointer">
          <input type="checkbox" v-model="twoFactorEnabled" @change="updateSecurity" class="sr-only peer">
          <div class="w-11 h-6 bg-gray-200 peer-focus:outline-none peer-focus:ring-2 peer-focus:ring-indigo-300 rounded-full peer peer-checked:after:translate-x-full peer-checked:after:border-white after:content-[''] after:absolute after:top-[2px] after:left-[2px] after:bg-white after:border-gray-300 after:border after:rounded-full after:h-5 after:w-5 after:transition-all peer-checked:bg-indigo-600"></div>
        </label>
      </div>
      
      <!-- DEACTIVATE -->
      <div class="py-6 flex items-center justify-between">
        <div>
          <h3 class="text-sm font-medium text-gray-700">Deactivate my account</h3>
          <p class="text-sm text-gray-500">This will shut down your account.</p>
        </div>
        <button 
          @click="deactivateAccount"
          :disabled="loading"
          class="px-4 py-2 text-sm font-medium text-gray-700 bg-gray-100 border border-gray-300 rounded-lg hover:bg-gray-200 transition disabled:opacity-50">
          Deactivate
        </button>
      </div>

      <!-- DELETE -->
      <div class="py-6 flex items-center justify-between">
        <div>
          <h3 class="text-sm font-medium text-gray-700">Delete account</h3>
          <p class="text-sm text-gray-500">This will delete your account. your account will be permanently deleted.</p>
        </div>
        <button 
          @click="deleteAccount"
          :disabled="loading"
          class="px-4 py-2 text-sm font-medium text-white bg-red-500 border border-red-500 rounded-lg hover:bg-red-600 transition disabled:opacity-50">
          Delete
        </button>
      </div>
    </div>
  </div>
</template>
