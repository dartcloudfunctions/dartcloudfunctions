<script setup>
import { ref, reactive, onMounted } from 'vue';
import axios from 'axios';
import { useUserProfile } from '../../composables/useUserProfile';
import {
  fetchAvatarObjectUrl,
  uploadAvatarFile,
  deleteAvatarFile
} from '../../utils/avatar';
import { useApiBaseUrl } from '~/composables/useApiBaseUrl';

// --- Configuration ---
const API_BASE_URL = useApiBaseUrl();
const AVATAR_ENDPOINT = `${API_BASE_URL}/api/v1/me/avatar`;
const DEFAULT_AVATAR = 'https://via.placeholder.com/150/0000FF/808080?text=S';

const { globalAvatarUrl, setGlobalAvatar } = useUserProfile();

// --- State ---
const loading = ref(false);
const fileInput = ref(null); // Reference to the hidden file input
const avatarPreview = ref(globalAvatarUrl.value || DEFAULT_AVATAR);

// Form Data
const form = reactive({
  display_name: 'Sophia Williams',
  email: 'sophia@alsocui.com',
  phone: '+33 120 204 482',
  language: 'en'
});

const refreshAvatar = async (token) => {
  try {
    const avatarUrl = await fetchAvatarObjectUrl(AVATAR_ENDPOINT, token);
    avatarPreview.value = avatarUrl || DEFAULT_AVATAR;
    setGlobalAvatar(avatarUrl);
  } catch (error) {
    globalThis.console.error('Error loading avatar:', error);
    avatarPreview.value = DEFAULT_AVATAR;
    setGlobalAvatar(null);
  }
};

const fetchUserProfile = async () => {
  loading.value = true;
  const token = globalThis.localStorage.getItem('idToken');

  try {
    const response = await axios.get(`${API_BASE_URL}/api/v1/me`, {
      headers: { Authorization: `Bearer ${token}` }
    });

    const data = response.data;
    form.display_name = data.display_name || data.name || form.display_name;
    form.email = data.email || form.email;
    form.phone = data.phone || form.phone;
    form.language = data.language || form.language;

    await refreshAvatar(token);
  } catch (error) {
    globalThis.console.error('Error fetching profile:', error);
  } finally {
    loading.value = false;
  }
};

onMounted(() => {
  fetchUserProfile();
});

// --- API Actions ---

// 1. UPDATE USER PROFILE (PUT)
const updateProfile = async () => {
  loading.value = true;
  const token = globalThis.localStorage.getItem('idToken');

  try {
    // Add headers as the 3rd argument
    const response = await axios.put(`${API_BASE_URL}/api/v1/me`, {
      display_name: form.display_name,
      phone: form.phone,
      language: form.language,
      email: form.email
    }, {
      headers: {
        'Authorization': `Bearer ${token}` // <--- FIXED
      }
    });
    
    globalThis.alert('Profile updated successfully!');
    globalThis.console.log('Update response:', response.data);
  } catch (error) {
    globalThis.console.error('Error updating profile:', error);
    globalThis.alert('Failed to update profile.');
  } finally {
    loading.value = false;
  }
};

// 2. UPLOAD AVATAR (POST)
const triggerFileInput = () => {
  fileInput.value.click();
};

const handleFileUpload = async (event) => {
  const file = event.target.files[0];
  if (!file) return;

  loading.value = true;
  const token = globalThis.localStorage.getItem('idToken');

  try {
    await uploadAvatarFile(AVATAR_ENDPOINT, token, file);
    await refreshAvatar(token);
    globalThis.alert('Avatar uploaded successfully');
  } catch (error) {
    globalThis.console.error('Error uploading avatar:', error);
    globalThis.alert('Failed to upload avatar.');
  } finally {
    loading.value = false;
  }
};

// 3. DELETE AVATAR (DELETE)
const deleteAvatar = async () => {
  if (!globalThis.confirm("Are you sure you want to delete your avatar?")) return;

  loading.value = true;
  // Retrieve token
  const token = globalThis.localStorage.getItem('idToken');

  try {
    await deleteAvatarFile(AVATAR_ENDPOINT, token);
    avatarPreview.value = DEFAULT_AVATAR;
    setGlobalAvatar(null);
    globalThis.alert('Avatar deleted.');
  } catch (error) {
    globalThis.console.error('Error deleting avatar:', error);
    globalThis.alert('Failed to delete avatar.');
  } finally {
    loading.value = false;
  }
};
</script>

<template>
  <div class="pt-8">
    <h2 class="text-xl font-semibold text-gray-800 mb-8 flex items-center space-x-2">
      <svg class="w-6 h-6 text-gray-500" fill="currentColor" viewBox="0 0 20 20">
        <path fill-rule="evenodd" d="M10 9a3 3 0 100-6 3 3 0 000 6zm-7 9a7 7 0 1114 0H3z" clip-rule="evenodd"></path>
      </svg>
      <span>General Settings</span>
    </h2>

    <form @submit.prevent="updateProfile" class="divide-y divide-gray-200">
      
      <!-- AVATAR SECTION -->
      <div class="py-6 flex">
        <div class="w-1/3 pr-8 space-y-1 pt-1">
          <h3 class="text-sm font-medium text-gray-700">Avatar</h3>
          <p class="text-sm text-gray-500">Update your profile picture</p>
        </div>
        <div class="w-2/3 flex items-start space-x-4">
          <img class="w-16 h-16 rounded-full object-cover" :src="avatarPreview" alt="Avatar"/>
          
          <div class="pt-1">
            <div class="flex items-center space-x-3 mb-1">
              <button 
                type="button" 
                @click="triggerFileInput"
                class="px-3 py-1 border border-gray-300 rounded-md text-sm font-medium text-gray-700 hover:bg-gray-50 transition">
                Upload image
              </button>
              
              <input 
                type="file" 
                ref="fileInput" 
                class="hidden" 
                accept="image/png, image/jpeg, image/jpg" 
                @change="handleFileUpload"
              />

              <button 
                type="button" 
                @click="deleteAvatar"
                class="p-1 text-gray-400 hover:text-red-600 rounded-full transition" title="Delete Avatar">
                <svg class="w-5 h-5" fill="currentColor" viewBox="0 0 20 20">
                  <path fill-rule="evenodd" d="M9 2a1 1 0 00-.894.553L7.382 4H4a1 1 0 000 2v10a2 2 0 002 2h8a2 2 0 002-2V6a1 1 0 100-2h-3.382l-.724-1.447A1 1 0 0011 2H9zM7 8a1 1 0 012 0v6a1 1 0 11-2 0V8zm6 0a1 1 0 01-2 0v6a1 1 0 112 0V8z" clip-rule="evenodd"></path>
                </svg>
              </button>
            </div>
            <p class="text-xs text-gray-500">We support JPEG, PNG, GIF, or WebP files. 5MB max.</p>
          </div>
        </div>
      </div>

      <!-- PERSONAL INFO SECTION -->
      <div class="py-6 flex">
        <div class="w-1/3 pr-8 space-y-1 pt-1">
          <h3 class="text-sm font-medium text-gray-700">Personal Information</h3>
          <p class="text-sm text-gray-500">Edit your personal information</p>
        </div>
        <div class="w-2/3 space-y-4">
          <div>
            <label for="display_name" class="block text-sm font-medium text-gray-700">
              Full name <span class="text-red-500">*</span>
            </label>
            <div class="mt-1">
              <input type="text" id="display_name" v-model="form.display_name" class="block w-full rounded-md border-gray-300 shadow-sm focus:border-gray-500 focus:ring-gray-500 sm:text-sm p-2.5 border"/>
            </div>
          </div>

          <div>
            <label for="email" class="block text-sm font-medium text-gray-700">
              Email <span class="text-red-500">*</span>
            </label>
            <div class="mt-1 space-y-1">
              <input type="email" id="email" v-model="form.email" class="block w-full rounded-md border-gray-300 shadow-sm focus:border-gray-500 focus:ring-gray-500 sm:text-sm p-2.5 border"/>
            </div>
          </div>
        </div>
      </div>

      <!-- PHONE NUMBER SECTION -->
      <div class="py-6 flex">
        <div class="w-1/3 pr-8 space-y-1 pt-1">
          <h3 class="text-sm font-medium text-gray-700">Phone number</h3>
          <p class="text-sm text-gray-500">Update your phone number</p>
        </div>
        <div class="w-2/3 space-y-4">
          <div>
            <label for="phone" class="block text-sm font-medium text-gray-700">
              Phone number <span class="text-red-500">*</span>
            </label>
            <div class="mt-1">
              <input type="tel" id="phone" v-model="form.phone" class="block w-full rounded-md border-gray-300 shadow-sm focus:border-gray-500 focus:ring-gray-500 sm:text-sm p-2.5 border"/>
            </div>
          </div>
        </div>
      </div>

      <!-- LANGUAGE SECTION -->
      <div class="py-6 flex">
        <div class="w-1/3 pr-8 space-y-1 pt-1">
          <h3 class="text-sm font-medium text-gray-700">Language</h3>
          <p class="text-sm text-gray-500">Select language</p>
        </div>
        <div class="w-2/3 space-y-4">
          <div>
            <label for="language" class="block text-sm font-medium text-gray-700">
              Language <span class="text-red-500">*</span>
            </label>
            <div class="mt-1">
              <select id="language" v-model="form.language" class="block w-full rounded-md border-gray-300 shadow-sm focus:border-gray-500 focus:ring-gray-500 sm:text-sm p-2.5 border">
                <option value="en">English</option>
                <option value="es">Spanish</option>
                <option value="fr">French</option>
              </select>
            </div>
          </div>
        </div>
      </div>
      
      <!-- ACTION BUTTONS -->
      <div class="pt-6 flex justify-end space-x-3">
        <button type="button" class="px-4 py-2 text-sm font-medium text-gray-700 bg-white border border-gray-300 rounded-md shadow-sm hover:bg-gray-50 transition">
          Cancel
        </button>
        <button 
          type="submit" 
          :disabled="loading"
          class="px-4 py-2 text-sm font-medium text-white bg-indigo-600 border border-transparent rounded-md shadow-sm hover:bg-indigo-700 transition disabled:opacity-50">
          {{ loading ? 'Saving...' : 'Save Changes' }}
        </button>
      </div>
    </form>
  </div>
</template>
