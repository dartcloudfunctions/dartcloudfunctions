<script setup>
import { ref } from 'vue';
import axios from 'axios';
import { useApiBaseUrl } from '~/composables/useApiBaseUrl';
import { getAuth } from "firebase/auth";
import { usePasswordTwoFactor } from '~/composables/usePasswordTwoFactor';

// --- Configuration ---
const API_BASE_URL = useApiBaseUrl();

// --- State ---
const loading = ref(false);
const setupPasswordLoading = ref(false);
const newPassword = ref('');
const showPassword = ref(false);
const {
  accountEmail,
  hasPasswordProvider,
  signInProviderLabel,
  loadSignInProviders,
} = usePasswordProvider();
const {
  loading: mfaLoading,
  errorMessage: mfaErrorMessage,
  infoMessage: mfaInfoMessage,
  setupMessage: mfaSetupMessage,
  factors: mfaFactors,
  enrollment: mfaEnrollment,
  verificationCode: mfaVerificationCode,
  phoneNumber: mfaPhoneNumber,
  selectedCountryCode: mfaSelectedCountryCode,
  countryOptions: mfaCountryOptions,
  phonePlaceholder: mfaPhonePlaceholder,
  emailVerified: mfaEmailVerified,
  accountEmail: mfaAccountEmail,
  isBusy: mfaBusy,
  hasEnrollmentData: mfaHasEnrollmentData,
  isEnabled: mfaEnabled,
  primaryFactor: mfaPrimaryFactor,
  loadStatus: refreshMfaStatus,
  startEnrollment: startMfaEnrollment,
  verifyEnrollment: verifyMfaEnrollment,
  removeFactor: removeMfaFactor,
  disableAllFactors: disableAllMfaFactors,
  handleToggleMfa,
  cancelEnrollment: cancelMfaEnrollment,
  sendVerificationEmail: sendMfaVerificationEmail,
} = usePasswordTwoFactor();

// --- Actions ---

// 1. CHANGE PASSWORD
const changePassword = async () => {
  if (!newPassword.value) {
    alert("Please enter a new password.");
    return;
  }
  loading.value = true;
  const token = localStorage.getItem('idToken');

  try {
    await axios.put(`${API_BASE_URL}/api/v1/me/password`, 
      { password: newPassword.value }, 
      { headers: { 'Authorization': `Bearer ${token}` } }
    );
    alert('Password changed successfully!');
    newPassword.value = ''; 
  } catch (error) {
    console.error('Error changing password:', error);
    const msg = error.response?.data?.error || 'Failed to change password.';
    alert(msg);
  } finally {
    loading.value = false;
  }
};

const sendPasswordSetupEmail = async () => {
  if (!accountEmail.value) {
    alert('This account does not have an email address available.');
    return;
  }

  setupPasswordLoading.value = true;

  try {
    await axios.post(`${API_BASE_URL}/api/v1/auth/forgot-password`, {
      email: accountEmail.value,
    });
    alert('Password setup email sent. Check your inbox to create a password.');
    await loadSignInProviders();
  } catch (error) {
    console.error('Error sending password setup email:', error);
    const msg = error.response?.data?.error || 'Failed to send password setup email.';
    alert(msg);
  } finally {
    setupPasswordLoading.value = false;
  }
};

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
  if (!confirm("WARNING: This will permanently delete your account. Are you sure?")) return;

  loading.value = true;

  try {
    const auth = getAuth();
    const user = auth.currentUser;

    if (!user) {
      alert("User not logged in");
      return;
    }

    const token = await user.getIdToken(true); // ✅ safe here

    await axios.delete(`${API_BASE_URL}/api/v1/me`, {
      headers: {
        Authorization: `Bearer ${token}`
      }
    });

    alert("Account deleted");
    localStorage.removeItem("idToken");
    window.location.href = "/";

  } catch (error) {
    console.error(error);
    alert(error.response?.data?.error || "Delete failed");
  } finally {
    loading.value = false;
  }
};


const togglePasswordVisibility = () => {
  showPassword.value = !showPassword.value;
};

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
      
      <!-- CHANGE PASSWORD -->
      <div class="py-6 flex">
        <div class="w-1/3 pr-8 space-y-1 pt-1">
          <h3 class="text-sm font-medium text-gray-700">Password</h3>
          <p class="text-sm text-gray-500">View and edit your password</p>
        </div>
        <div v-if="hasPasswordProvider" class="w-2/3 space-y-4">
          <div>
            <label for="new-password" class="block text-sm font-medium text-gray-700">
              Password <span class="text-red-500">*</span>
            </label>
            <div class="mt-1 flex space-x-3">
              <input 
                :type="showPassword ? 'text' : 'password'" 
                id="new-password" 
                v-model="newPassword"
                placeholder="Enter new password"
                class="flex-grow rounded-md border-gray-300 shadow-sm sm:text-sm p-2.5 border"
              />
              <button @click="togglePasswordVisibility" type="button" class="text-gray-400 hover:text-gray-600 p-2">
                <svg v-if="!showPassword" class="w-5 h-5" fill="none" stroke="currentColor" viewBox="0 0 24 24"><path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M15 12a3 3 0 11-6 0 3 3 0 016 0z"></path><path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M2.458 12C3.732 7.943 7.523 5 12 5c4.478 0 8.268 2.943 9.542 7-1.274 4.057-5.064 7-9.542 7-4.477 0-8.268-2.943-9.542-7z"></path></svg>
                <svg v-else class="w-5 h-5" fill="none" stroke="currentColor" viewBox="0 0 24 24"><path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M13.875 18.825A10.05 10.05 0 0112 19c-4.478 0-8.268-2.943-9.543-7a9.97 9.97 0 011.563-3.029m5.858.908a3 3 0 114.243 4.243M9.878 9.878l4.242 4.242M9.88 9.88l-3.29-3.29m7.532 7.532l3.29 3.29M3 3l3.59 3.59m0 0A9.953 9.953 0 0112 5c4.478 0 8.268 2.943 9.543 7a10.025 10.025 0 01-4.132 5.411m0 0L21 21"></path></svg>
              </button>
            </div>
          </div>
          <button 
            @click="changePassword"
            :disabled="loading"
            class="px-4 py-2 text-sm font-medium text-gray-700 bg-gray-100 border border-gray-300 rounded-lg hover:bg-gray-200 transition disabled:opacity-50">
            Change password
          </button>
        </div>
        <div v-else class="w-2/3 rounded-lg border border-gray-200 bg-gray-50 p-4">
            <p class="text-sm font-medium text-gray-900">
              {{ signInProviderLabel }} connected
            </p>
            <p class="mt-1 text-sm text-gray-500">
              This account signs in with {{ signInProviderLabel }}. Send a setup email if you want to add a password login.
            </p>
            <button
              type="button"
              class="mt-3 px-4 py-2 text-sm font-medium text-gray-700 bg-white border border-gray-300 rounded-lg hover:bg-gray-100 transition disabled:opacity-50"
              :disabled="setupPasswordLoading"
              @click="sendPasswordSetupEmail"
            >
              {{ setupPasswordLoading ? 'Sending...' : 'Send password setup email' }}
            </button>
        </div>
      </div>

      <!-- 2-STEP VERIFICATION -->
      <div class="py-6 space-y-4">
        <div class="flex items-start justify-between gap-4">
          <div class="space-y-1">
            <h3 class="text-sm font-medium text-gray-700">2-step verification</h3>
            <p class="text-sm text-gray-500">Make your account extra secure with SMS verification.</p>
          </div>
          <button
            type="button"
            class="relative inline-flex h-7 w-12 items-center rounded-full transition-colors"
            :class="mfaEnabled ? 'bg-indigo-600' : 'bg-gray-300'"
            :disabled="mfaBusy || !mfaEmailVerified"
            :aria-pressed="mfaEnabled"
            :aria-label="mfaEnabled ? 'Disable SMS verification' : 'Enable SMS verification'"
            @click="handleToggleMfa"
          >
            <span
              class="inline-block h-5 w-5 transform rounded-full bg-white shadow transition-transform"
              :class="mfaEnabled ? 'translate-x-6' : 'translate-x-1'"
            />
          </button>
        </div>

        <div class="rounded-lg border border-gray-200 bg-gray-50 p-4 space-y-4">
          <div v-if="!mfaEmailVerified" class="rounded-lg border border-amber-200 bg-amber-50 px-4 py-3 text-sm text-amber-800">
            <span v-if="mfaAccountEmail">
              Your email (<span class="font-medium">{{ mfaAccountEmail }}</span>) is not verified yet. Please verify it first, then you can enable SMS 2-step verification.
              <button
                type="button"
                class="ml-2 font-medium text-amber-900 underline"
                @click="sendMfaVerificationEmail"
              >
                Send verification email
              </button>
            </span>
            <span v-else>
              This Firebase account does not have an email address. Please sign in with an email/password account or add an email first.
            </span>
          </div>

          <div class="flex items-center justify-between gap-3">
            <p class="text-sm text-gray-500">
              Status:
              <span class="font-medium text-gray-900">
                {{ mfaEnabled ? 'Enabled' : mfaHasEnrollmentData ? 'Setup in progress' : 'Disabled' }}
              </span>
            </p>
            <button
              type="button"
              class="text-sm font-medium text-indigo-600 hover:underline disabled:cursor-not-allowed disabled:opacity-60"
              :disabled="mfaBusy"
              @click="refreshMfaStatus"
            >
              {{ mfaLoading ? 'Refreshing...' : 'Refresh status' }}
            </button>
          </div>

          <p v-if="mfaInfoMessage" class="rounded-lg bg-white px-4 py-3 text-sm text-gray-600">
            {{ mfaInfoMessage }}
          </p>
          <p v-if="mfaSetupMessage" class="rounded-lg bg-blue-50 px-4 py-3 text-sm text-blue-700">
            {{ mfaSetupMessage }}
          </p>
          <p v-if="mfaErrorMessage" class="rounded-lg bg-red-50 px-4 py-3 text-sm text-red-700">
            {{ mfaErrorMessage }}
          </p>

          <div v-if="!mfaEnabled" class="grid gap-4 lg:grid-cols-[240px_1fr]">
            <div class="rounded-xl border border-gray-200 bg-white p-4">
              <p class="text-sm font-medium text-gray-900">SMS verification</p>
              <p class="mt-2 text-xs text-gray-500">
                Enter a phone number, send a code, then verify it to enable 2-step verification.
              </p>
            </div>

            <div class="space-y-3">
              <div>
                <label for="mfa-phone-enterprise" class="block text-sm font-medium text-gray-700">
                  Phone number
                </label>
                <div class="mt-1 grid gap-2 sm:grid-cols-[220px_1fr]">
                  <select
                    v-model="mfaSelectedCountryCode"
                    class="rounded-md border border-gray-300 p-2.5 text-sm shadow-sm"
                  >
                    <option
                      v-for="country in mfaCountryOptions"
                      :key="country.code"
                      :value="country.code"
                    >
                      {{ country.label }}
                    </option>
                  </select>
                  <input
                    id="mfa-phone-enterprise"
                    v-model="mfaPhoneNumber"
                    type="tel"
                    autocomplete="tel"
                    :placeholder="mfaPhonePlaceholder"
                    class="w-full rounded-md border border-gray-300 p-2.5 text-sm shadow-sm"
                  />
                </div>
              </div>

              <div v-if="mfaHasEnrollmentData">
                <label for="mfa-code-enterprise" class="block text-sm font-medium text-gray-700">
                  Verification code
                </label>
                <input
                  id="mfa-code-enterprise"
                  v-model="mfaVerificationCode"
                  type="text"
                  inputmode="numeric"
                  autocomplete="one-time-code"
                  maxlength="6"
                  placeholder="Enter 6-digit code"
                  class="mt-1 w-full rounded-md border border-gray-300 p-2.5 text-sm shadow-sm"
                />
                <p class="mt-2 text-xs text-gray-500">
                  {{ mfaEnrollment.hintText || 'Enter the code sent to your phone.' }}
                </p>
              </div>

              <div class="flex flex-wrap gap-2">
                <button
                  type="button"
                  class="px-4 py-2 text-sm font-medium text-white bg-indigo-600 rounded-lg hover:bg-indigo-700 transition disabled:opacity-50"
                  :disabled="mfaBusy || !mfaPhoneNumber.trim() || !mfaEmailVerified"
                  @click="startMfaEnrollment"
                >
                  Send code
                </button>
                <button
                  v-if="mfaHasEnrollmentData"
                  type="button"
                  class="px-4 py-2 text-sm font-medium text-white bg-indigo-600 rounded-lg hover:bg-indigo-700 transition disabled:opacity-50"
                  :disabled="mfaBusy"
                  @click="verifyMfaEnrollment"
                >
                  Verify and enable
                </button>
                <button
                  v-if="mfaHasEnrollmentData"
                  type="button"
                  class="px-4 py-2 text-sm font-medium text-gray-700 bg-gray-100 border border-gray-300 rounded-lg hover:bg-gray-200 transition disabled:opacity-50"
                  :disabled="mfaBusy"
                  @click="cancelMfaEnrollment"
                >
                  Cancel setup
                </button>
              </div>
            </div>
          </div>

          <div v-else class="space-y-3">
            <div class="flex items-center justify-between gap-3">
              <div>
                <p class="text-sm font-medium text-gray-900">
                  Primary factor: {{ mfaPrimaryFactor?.phoneNumber || mfaPrimaryFactor?.displayName || 'SMS verification' }}
                </p>
                <p class="text-xs text-gray-500">
                  Remove a factor or disable SMS verification from here.
                </p>
              </div>
              <button
                type="button"
                class="px-4 py-2 text-sm font-medium text-gray-700 bg-gray-100 border border-gray-300 rounded-lg hover:bg-gray-200 transition disabled:opacity-50"
                :disabled="mfaBusy"
                @click="disableAllMfaFactors"
              >
                Disable 2-step verification
              </button>
            </div>

            <div class="space-y-2">
              <div
                v-for="factor in mfaFactors"
                :key="factor.uid"
                class="flex items-center justify-between rounded-lg border border-gray-200 bg-white px-4 py-3"
              >
                <div>
                  <p class="text-sm font-medium text-gray-900">
                    {{ factor.phoneNumber || factor.displayName || 'SMS verification' }}
                  </p>
                  <p class="text-xs text-gray-500">Factor ID: {{ factor.uid }}</p>
                </div>
                <button
                  type="button"
                  class="text-sm font-medium text-red-600 hover:text-red-700 disabled:opacity-50"
                  :disabled="mfaBusy"
                  @click="removeMfaFactor(factor.uid)"
                >
                  Remove
                </button>
              </div>
            </div>
          </div>
        </div>
      </div>

      <div id="password-mfa-recaptcha" class="absolute left-[-9999px] top-0 h-0 w-0 overflow-hidden" aria-hidden="true"></div>
      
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
