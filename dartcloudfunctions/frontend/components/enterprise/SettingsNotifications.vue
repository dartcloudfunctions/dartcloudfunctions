<script setup>
import { ref, reactive, onMounted } from 'vue';
import axios from 'axios';
import { getAuth } from 'firebase/auth';
import { toast } from 'vue3-toastify';
import { useApiBaseUrl } from '~/composables/useApiBaseUrl';

// --- Configuration ---
const API_BASE_URL = useApiBaseUrl();

// --- State ---
const loading = ref(false);
const saving = ref(false);
const desktopToggleBusy = ref(false);
const nuxtApp = useNuxtApp();
const runtimeConfig = useRuntimeConfig();

// Form state matching the API JSON structure
const form = reactive({
  notify_new_action: false,
  notify_new_environment: false,
  notify_new_user: false,
  notify_function: false,
  enable_desktop: false,
  enable_email: false
});

const getFreshIdToken = async () => {
  const currentUser = getAuth().currentUser;
  if (currentUser) {
    try {
      return await currentUser.getIdToken(true);
    } catch (error) {
      console.error('Failed to refresh Firebase ID token:', error);
    }
  }

  return localStorage.getItem('idToken');
};

const wait = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

// --- API Actions ---

// 1. FETCH SETTINGS (GET)
const fetchSettings = async () => {
  loading.value = true;
  const token = await getFreshIdToken();

  try {
    const response = await axios.get(`${API_BASE_URL}/api/setting/notification/`, {
      headers: { 'Authorization': `Bearer ${token}` }
    });

    // Update form with data from API
    // We use Object.assign to update the reactive object efficiently
    Object.assign(form, response.data);

  } catch (error) {
    console.error('Error fetching notification settings:', error);
    // Optional: Only alert on critical errors, silent fail is sometimes better for GET
  } finally {
    loading.value = false;
  }
};

// 2. UPDATE SETTINGS (PUT)
const updateSettings = async () => {
  saving.value = true;
  const token = await getFreshIdToken();

  if (!token) {
    toast.error('Your session expired. Please log in again and retry.');
    saving.value = false;
    return;
  }

  try {
    await axios.put(`${API_BASE_URL}/api/setting/notification/`, form, {
      headers: {
        'Content-Type': 'application/json',
        'Authorization': `Bearer ${token}`
      }
    });

    toast.success('Notification settings updated successfully!');
  } catch (error) {
    console.error('Error updating settings:', error);
    toast.error('Failed to update settings.');
  } finally {
    saving.value = false;
  }
};

// Load data on mount
onMounted(() => {
  fetchSettings();
});

const onDesktopToggle = async () => {
  if (desktopToggleBusy.value) return;
  desktopToggleBusy.value = true;

  try {
    if (!form.enable_desktop) return;

    if (!nuxtApp.$fcm?.supported) {
      toast.error('Desktop notifications are not supported by this browser.');
      form.enable_desktop = false;
      return;
    }

    if (!runtimeConfig.public.firebaseVapidKey) {
      toast.error('Missing VAPID key (NUXT_PUBLIC_FIREBASE_VAPID_KEY). Web push cannot be enabled.');
      form.enable_desktop = false;
      return;
    }

    const permission = await nuxtApp.$fcm.ensurePermission();
    if (permission !== 'granted') {
      toast.error(
        permission === 'denied'
          ? 'Desktop notifications are blocked in browser site settings. Allow them, refresh the page, and try again.'
          : 'Desktop notifications permission was dismissed. Please allow it to enable desktop notifications.'
      );
      form.enable_desktop = false;
      return;
    }

    let token = await nuxtApp.$fcm.ensureToken();
    if (!token) {
      await wait(300);
      token = await nuxtApp.$fcm.ensureToken();
    }

    if (!token) {
      toast.error('Failed to register for desktop notifications. Check browser console logs.');
      form.enable_desktop = false;
    }
  } finally {
    desktopToggleBusy.value = false;
  }
};
</script>

<template>
  <div class="space-y-8 p-6 bg-white rounded-xl relative">
    
    <!-- Header -->
    <div class="border-b pb-4 flex justify-between items-center">
      <h2 class="text-2xl font-semibold text-gray-900">Notifications</h2>
      <span v-if="loading" class="text-sm text-gray-500">Loading...</span>
    </div>

    <!-- GENERAL ALERTS SECTION -->
    <section class="space-y-4">
      <div class="flex justify-between items-center">
        <h3 class="text-lg font-medium text-gray-900">Notify me when</h3>
        <a href="#" class="text-sm text-indigo-600 hover:text-indigo-800">About notifications?</a>
      </div>
      
      <div class="space-y-3">
        <!-- New Action -->
        <div class="flex items-center">
          <input 
            id="notify-new-action" 
            type="checkbox" 
            v-model="form.notify_new_action"
            class="h-4 w-4 text-indigo-600 border-gray-300 rounded focus:ring-indigo-500"
          >
          <label for="notify-new-action" class="ml-3 text-base text-gray-700">New Action</label>
        </div>

        <!-- New Environment -->
        <div class="flex items-center">
          <input 
            id="notify-new-environment" 
            type="checkbox" 
            v-model="form.notify_new_environment"
            class="h-4 w-4 text-indigo-600 border-gray-300 rounded focus:ring-indigo-500"
          >
          <label for="notify-new-environment" class="ml-3 text-base text-gray-700">New environnement</label>
        </div>

        <!-- New User -->
        <div class="flex items-center">
          <input 
            id="notify-new-user" 
            type="checkbox" 
            v-model="form.notify_new_user"
            class="h-4 w-4 text-indigo-600 border-gray-300 rounded focus:ring-indigo-500"
          >
          <label for="notify-new-user" class="ml-3 text-base text-gray-700">New user</label>
        </div>

        <!-- Function -->
        <div class="flex items-center">
          <input 
            id="notify-function" 
            type="checkbox" 
            v-model="form.notify_function"
            class="h-4 w-4 text-indigo-600 border-gray-300 rounded focus:ring-indigo-500"
          >
          <label for="notify-function" class="ml-3 text-base text-gray-700">Function</label>
        </div>
      </div>
    </section>

    <hr class="border-gray-200">

    <!-- DESKTOP TOGGLE SECTION -->
    <section class="flex items-start justify-between">
      <div>
        <h3 class="text-lg font-medium text-gray-900">Desktop notifications</h3>
        <p class="mt-1 text-sm text-gray-500">Receive push notification whenever your organisation requires your attentions</p>
      </div>
      
      <label for="desktop-toggle" class="relative inline-flex items-center cursor-pointer">
        <input 
          id="desktop-toggle" 
          type="checkbox" 
          v-model="form.enable_desktop"
          @change="onDesktopToggle"
          class="sr-only peer"
        >
        <div class="w-11 h-6 bg-gray-200 peer-focus:outline-none peer-focus:ring-4 peer-focus:ring-indigo-300 rounded-full peer peer-checked:after:translate-x-full peer-checked:after:border-white after:content-[''] after:absolute after:top-[2px] after:left-[2px] after:bg-white after:border-gray-300 after:border after:rounded-full after:h-5 after:w-5 after:transition-all peer-checked:bg-indigo-600"></div>
      </label>
    </section>

    <hr class="border-gray-200">

    <!-- EMAIL TOGGLE SECTION -->
    <section class="flex items-start justify-between">
      <div>
        <h3 class="text-lg font-medium text-gray-900">Email notifications</h3>
        <p class="mt-1 text-sm text-gray-500">Receive push notification whenever your organisation requires your attentions</p>
      </div>

      <label for="email-toggle" class="relative inline-flex items-center cursor-pointer">
        <input 
          id="email-toggle" 
          type="checkbox" 
          v-model="form.enable_email"
          class="sr-only peer"
        >
        <div class="w-11 h-6 bg-gray-200 peer-focus:outline-none peer-focus:ring-4 peer-focus:ring-indigo-300 rounded-full peer peer-checked:after:translate-x-full peer-checked:after:border-white after:content-[''] after:absolute after:top-[2px] after:left-[2px] after:bg-white after:border-gray-300 after:border after:rounded-full after:h-5 after:w-5 after:transition-all peer-checked:bg-indigo-600"></div>
      </label>
    </section>

    <!-- NEW UPDATE BUTTON -->
    <div class="pt-4 border-t border-gray-200">
      <button 
        @click="updateSettings"
        :disabled="saving || loading"
        class="w-full px-4 py-2 text-white font-semibold bg-indigo-600 border border-transparent rounded-lg shadow-sm hover:bg-indigo-700 transition duration-150 disabled:opacity-50 disabled:cursor-not-allowed"
      >
        {{ saving ? 'Saving...' : 'Update Notifications' }}
      </button>
    </div>

  </div>
</template>
