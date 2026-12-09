<script setup>
/* =======================================================
   🧩 Imports
======================================================= */
import { ref, defineEmits } from 'vue'
import { v4 as uuidv4 } from 'uuid'
import { useRouter } from 'vue-router'
import { useApiV1BaseUrl } from '~/composables/useApiBaseUrl'

/* =======================================================
   ⚙️ Setup
======================================================= */
const router = useRouter()
const emit = defineEmits(['created'])

/* =======================================================
   📊 Reactive State
======================================================= */
const organization = ref('')
const projectName = ref('')
const loading = ref(false)
const errorMessage = ref('')

const API_BASE = useApiV1BaseUrl()

/* =======================================================
   🚀 Methods
======================================================= */
const handleCreate = async () => {
  const idToken = localStorage.getItem('idToken')

  if (!idToken) {
    errorMessage.value = 'You must be logged in to create a project.'
    return
  }

  if (!organization.value || !projectName.value) {
    errorMessage.value = 'Please fill in all required fields.'
    return
  }

  loading.value = true
  errorMessage.value = ''

  try {
    const payload = {
      uid: uuidv4(),
      organization_name: organization.value,
      project_name: projectName.value
    }

    const response = await fetch(`${API_BASE}/create-projects`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'Authorization': `Bearer ${idToken}`
      },
      body: JSON.stringify(payload)
    })

    if (!response.ok) {
      const errText = await response.text()
      throw new Error(`API request failed: ${errText}`)
    }

    const responseData = await response.json()
    console.log('✅ Project created:', responseData)

    // ✅ FIX: Check if response has .data wrapper or is the object directly
    const projectToSave = responseData.data ? responseData.data : responseData

    // Save locally
    localStorage.setItem('project_created', JSON.stringify(projectToSave))
    // Save org name using the key expected by ProjectDropdown ('current_organization')
    localStorage.setItem('current_organization', organization.value)
    // Save org name using the key expected by EntHome ('organization_name') for safety
    localStorage.setItem('organization_name', organization.value)

    emit('created', projectToSave)
    router.push('/enterprise') // redirect
  } 
  catch (err) {
    console.error('❌ Error creating project:', err)
    errorMessage.value = 'Failed to create project.'
  } 
  finally {
    loading.value = false
  }
}
</script>

<template>
  <div class="fixed inset-0 z-50 flex items-center justify-center bg-black/80">
    <div class="relative bg-white rounded-lg shadow-lg p-6 w-full max-w-md">
      <!-- Header -->
      <h2 class="text-xl font-bold text-center pb-2">
        🎉 Welcome To <span class="text-[#42489E]">Dartcloud Function!</span> 🎉
      </h2>

      <!-- Form Fields -->
      <div class="flex flex-col gap-4">
        <div class="flex flex-col gap-1">
          <label class="text-sm font-medium">
            Organization name <span class="text-red-500">*</span>
          </label>
          <input
            v-model="organization"
            type="text"
            placeholder="Enter organization name"
            class="w-full border rounded-md px-3 py-2 focus:outline-none focus:ring-2 focus:ring-[#42489E]"
          />
        </div>

        <div class="flex flex-col gap-1">
          <label class="text-sm font-medium">
            Project Name <span class="text-red-500">*</span>
          </label>
          <input
            v-model="projectName"
            type="text"
            placeholder="Enter project name"
            class="w-full border rounded-md px-3 py-2 focus:outline-none focus:ring-2 focus:ring-[#42489E]"
          />
        </div>
      </div>

      <!-- Error -->
      <div v-if="errorMessage" class="text-red-500 text-sm mt-2">
        {{ errorMessage }}
      </div>

      <!-- Button -->
      <button
        @click="handleCreate"
        :disabled="!organization || !projectName || loading"
        class="mt-4 w-full py-2 rounded-md font-medium transition"
        :class="!organization || !projectName || loading
          ? 'bg-gray-300 text-gray-500 cursor-not-allowed'
          : 'bg-[#42489E] text-white hover:opacity-90'"
      >
        {{ loading ? 'Creating...' : 'Create' }}
      </button>
    </div>
  </div>
</template>
