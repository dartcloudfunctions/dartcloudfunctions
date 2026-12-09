<script setup>
import { ref, reactive, watch, computed, onMounted } from 'vue';
import avatarApi from '@/services/avatarApi'
import { useAdminSettings } from '@/composables/useAdminSettings'
import { useUserProfile } from '@/composables/useUserProfile'
import { getAuth } from 'firebase/auth'
//
const adminId = ref(null)

onMounted(async () => {
  adminId.value = localStorage.getItem('adminId')

  if (adminId.value) {
    await fetchAvatar()
  }
})




const props = defineProps({
  settings: Object,
  loading: Boolean,
  error: String
})

const { updateGeneralSettings } = useAdminSettings()


// --- State ---
const loading = ref(false);
const fileInput = ref(null); // Reference to the hidden file input
const avatarPreview = ref('https://via.placeholder.com/150/0000FF/808080?text=S'); // Default or current user avatar

// Form Data
const form = reactive({
  display_name: '',
  email: '',
  phone: '',
  language: '',
  photoUrl: ''
})

watch(() => props.settings, (val) => {
  if (!val) return

  console.log("Avatar URL from API:", val.photoUrl)

  form.display_name = val.displayName
  form.email = val.email
  form.phone = val.phone
  form.language = val.language
  // avatarPreview.value = val.photoUrl
}, { immediate: true })

watchEffect(() => {
  console.log("Settings changed:", props.settings)
})


// --- API Actions ---

// 0. UPDATE USER PROFILE (PUT)
const updateProfile = async () => {
  if (!adminId.value) {
    alert('User not authenticated yet')
    return
  }

  loading.value = true
  try {
    await updateGeneralSettings(adminId.value, {
      display_name: form.display_name, // we map this inside composable
      email: form.email,
      phone: form.phone,
      language: form.language
    })

    alert('Settings updated successfully')
  } catch (err) {
    console.error(err)
    alert(err.message || 'Update failed')
  } finally {
    loading.value = false
  }
}

// 1. FETCH AVATAR (GET) - This can be used to refresh avatar after upload or on component mount
const fetchAvatar = async () => {
  if (!adminId.value) return

  try {
    const res = await avatarApi.get(
      `/api/v1/admin/settings/${adminId.value}/avatar`,
      {
        responseType: 'blob'
      }
    )

    avatarPreview.value = URL.createObjectURL(res.data)

  } catch (err) {
    avatarPreview.value = 'https://ui-avatars.com/api/?name=User'
    console.error(err)
  }
}

// 2. UPLOAD AVATAR (POST)
const triggerFileInput = () => {
  fileInput.value.click();
};

const fileToBase64 = (file) => {
  return new Promise((resolve, reject) => {
    const reader = new FileReader()

    reader.onload = () => {
      const base64 = reader.result.split(',')[1]
      resolve(base64)
    }

    reader.onerror = reject
    reader.readAsDataURL(file)
  })
}

const handleFileUpload = async (event) => {
  const file = event.target.files[0]
  if (!file || !adminId.value) return

  avatarPreview.value = URL.createObjectURL(file)

  try {
    loading.value = true

    const base64Image = await fileToBase64(file)

    await avatarApi.post(
      `/api/v1/admin/settings/${adminId.value}/avatar`,
      {
        image: base64Image,
        contentType: file.type
      }
    )

    fileInput.value.value = ''
    await fetchAvatar()

    alert('Avatar updated successfully')

  } catch (err) {
    console.error('Avatar upload failed:', err)
    alert('Avatar upload failed')
  } finally {
    loading.value = false
  }
}




// 3. DELETE AVATAR (DELETE)
const deleteAvatar = async () => {
  if (!confirm('Delete avatar?') || !adminId.value) return

  loading.value = true
  try {
    await avatarApi.delete(`/api/v1/admin/settings/${adminId.value}/avatar`)
    // avatarPreview.value = ''
    avatarPreview.value = 'https://via.placeholder.com/150'
    await fetchAvatar()
    alert('Avatar deleted')
  } catch (err) {
    console.error('Delete failed:', err)
    alert('Delete failed')
  } finally {
    loading.value = false
  }
}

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
            <p class="text-xs text-gray-500">We only support JPEG or PNG files. 1MB max.</p>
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
