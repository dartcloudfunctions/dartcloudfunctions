<script setup>
import { ref, reactive, onMounted } from 'vue';
import axios from 'axios';
import { useApiBaseUrl } from '~/composables/useApiBaseUrl';

// --- Configuration ---
const API_BASE_URL = useApiBaseUrl();
const { $firebaseAuth } = useNuxtApp();

// --- State ---
const loading = ref(false);
const saving = ref(false);

// Reactive form state
const form = reactive({
  mode: 'ALLOW_ALL', // Default
  allowed_ips: []    // Array to hold IP strings
});

const getAuthHeader = async () => {
  const auth = $firebaseAuth;
  await auth?.authStateReady?.();

  const firebaseToken = await auth?.currentUser?.getIdToken?.(true).catch(() => '');
  const storedToken =
    firebaseToken ||
    localStorage.getItem('idToken') ||
    localStorage.getItem('auth_token') ||
    useCookie('auth_token')?.value ||
    '';
  const token = storedToken.trim();

  if (!token) {
    throw new Error('Sign in again to manage IP restrictions.');
  }

  localStorage.setItem('idToken', token);
  localStorage.setItem('auth_token', token);

  return token.startsWith('Bearer ') ? token : `Bearer ${token}`;
};

// --- Actions ---

// 1. Add a new empty IP row
const addIp = () => {
  form.allowed_ips.push('');
};

// 2. Remove an IP row by index
const removeIp = (index) => {
  form.allowed_ips.splice(index, 1);
};

// 3. FETCH SETTINGS (GET)
const fetchSettings = async () => {
  loading.value = true;

  try {
    const authHeader = await getAuthHeader();
    const response = await axios.get(`${API_BASE_URL}/api/setting/ip-restrictions`, {
      headers: { 'Authorization': authHeader }
    });
    
    // Update form with data from API
    // Note: Handling the backend potentially returning "ALLOWALL" vs "ALLOW_ALL"
    let mode = response.data.mode;
    if (mode === 'ALLOWALL') mode = 'ALLOW_ALL'; 
    
    form.mode = mode;
    form.allowed_ips = response.data.allowed_ips || [];
    
    // Ensure at least one empty input if list is empty
    if (form.allowed_ips.length === 0) {
      addIp();
    }

  } catch (error) {
    console.error('Error fetching settings:', error);
    alert(error.message || 'Failed to load IP settings.');
  } finally {
    loading.value = false;
  }
};

// 4. SAVE SETTINGS (PUT)
const saveSettings = async () => {
  saving.value = true;

  try {
    const authHeader = await getAuthHeader();
    // Filter out empty strings before sending
    const cleanIps = form.allowed_ips.filter(ip => ip.trim() !== '');

    const payload = {
      mode: form.mode,
      allowed_ips: cleanIps
    };

    const response = await axios.put(`${API_BASE_URL}/api/setting/ip-restrictions`, payload, {
      headers: { 
        'Content-Type': 'application/json',
        'Authorization': authHeader 
      }
    });

    console.log('Success:', response.data);
    alert('IP restrictions updated successfully!');
    
    // Refresh data
    await fetchSettings();

  } catch (error) {
    console.error('Error saving settings:', error);
    // Show detailed error if available from backend
    const msg = error.response?.data?.message || 'Failed to update settings.';
    alert(msg);
  } finally {
    saving.value = false;
  }
};

// Load data when component mounts
onMounted(() => {
  fetchSettings();
});
</script>

<template>
  <div class="space-y-7 p-6 bg-white rounded-xl">
    
    <div class="border-b pb-4 flex justify-between items-center">
      <h2 class="text-xl font-medium text-gray-900">IP Restrictions</h2>
      <!-- Loading Indicator -->
      <span v-if="loading" class="text-sm text-gray-500">Loading settings...</span>
    </div>

    <!-- ALLOWED IPS SECTION -->
    <section class="space-y-3">
      <div class="flex items-center space-x-2">
        <label class="text-base font-normal text-gray-900">Allowed IPs</label>
        <span title="Enter IP addresses or CIDR ranges to be allowed.">
            <svg class="w-4 h-4 text-gray-400" fill="none" stroke="currentColor" viewBox="0 0 24 24"><path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M13 16h-1v-4h-1m1-4h.01M21 12a9 9 0 11-18 0 9 9 0 0118 0z"></path></svg>
        </span>
      </div>
      
      <!-- Dynamic List of IPs -->
      <div class="space-y-2">
        <div v-for="(ip, index) in form.allowed_ips" :key="index" class="flex items-center space-x-2">
          <input 
            type="text" 
            v-model="form.allowed_ips[index]" 
            class="w-full px-4 py-2 border border-gray-300 rounded-lg shadow-sm focus:ring-indigo-500 focus:border-indigo-500 text-gray-700"
            placeholder="e.g., 10.0.0.5 or 192.168.1.0/24"
          >
          <!-- Delete Button (Only show if more than 1 item) -->
          <button 
            @click="removeIp(index)"
            type="button"
            class="p-2 text-gray-400 hover:text-red-600 transition"
            title="Remove IP"
          >
            <svg class="w-5 h-5" fill="none" stroke="currentColor" viewBox="0 0 24 24"><path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M19 7l-.867 12.142A2 2 0 0116.138 21H7.862a2 2 0 01-1.995-1.858L5 7m5 4v6m4-6v6m1-10V4a1 1 0 00-1-1h-4a1 1 0 00-1 1v3M4 7h16"></path></svg>
          </button>
        </div>
      </div>
      
      <!-- Add Button -->
      <button 
        @click="addIp"
        type="button"
        class="w-full flex items-center justify-center space-x-2 px-4 py-2 border border-dashed border-gray-300 rounded-lg text-gray-600 bg-gray-50 hover:bg-gray-100 transition duration-150"
      >
        <svg class="w-5 h-5 text-gray-600" fill="none" stroke="currentColor" viewBox="0 0 24 24">
            <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M12 4v16m8-8H4"></path>
        </svg>
        <span>Add Another IP</span>
      </button>
    </section>

    <!-- MODE SECTION -->
    <section class="space-y-3 pt-3">
      <div class="flex items-center space-x-2">
        <label for="restriction-mode" class="text-base font-normal text-gray-900">Mode</label>
        <span title="Select whether to allow access only from the specified IPs.">
            <svg class="w-4 h-4 text-gray-400" fill="none" stroke="currentColor" viewBox="0 0 24 24"><path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M13 16h-1v-4h-1m1-4h.01M21 12a9 9 0 11-18 0 9 9 0 0118 0z"></path></svg>
        </span>
      </div>

      <div>
        <!-- 
           Note: Based on your error message, only ALLOW_ALL and ALLOW_LISTED are supported.
           I have removed 'Block Listed' to prevent API errors.
        -->
        <select 
          id="restriction-mode" 
          v-model="form.mode"
          class="w-full px-4 py-2 border border-gray-300 rounded-lg shadow-sm bg-white text-gray-700 focus:ring-indigo-500 focus:border-indigo-500"
        >
          <option value="ALLOW_ALL">Allow All (Public)</option>
          <option value="ALLOW_LISTED">Allow Only Listed IPs</option>
        </select>
      </div>
    </section>

    <!-- SAVE BUTTON -->
    <div class="pt-4 border-t border-gray-100 mt-4">
      <button 
        @click="saveSettings"
        :disabled="saving || loading"
        class="w-full px-4 py-2 text-white font-semibold bg-indigo-600 border border-transparent rounded-lg shadow-sm hover:bg-indigo-700 transition duration-150 disabled:opacity-50 disabled:cursor-not-allowed"
      >
        {{ saving ? 'Saving...' : 'Save Changes' }}
      </button>
    </div>

  </div>
</template>
