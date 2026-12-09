<script setup lang="ts">
import { ref } from "vue";
import { useRouter } from 'vue-router'; // ✅ Standard import
import { useNuxtApp } from 'nuxt/app';  // ✅ Standard import
import { useToast } from "vue-toastification";

// @ts-ignore
definePageMeta({
  layout: "membership",
});

const { $api } = useNuxtApp() as any;
const showModal = ref(false);
const router = useRouter();
const toast = useToast();

const form = ref({
  name: '',
  description: '',
  environmentSetup: ''
})

const onSubmit = async () => {
  const { name, description, environmentSetup } = form.value

  try {
    const res = await $api('/api/projects/', {
      method: 'POST',
      body: {
        description,
        name,
      },
    })
    // Success logic
  } catch (error: any) {
    console.error('Error:', error.data || error.message)
    toast.error(error.data?.message || 'Project creation failed. Please try again.')
  }
}

function openModal() {
  getUserStatus();
}

const getUserStatus = async () => {
  try {
    const userStatus = await $api('/auth/user-status', { method: 'GET' })
    if (userStatus) {
      localStorage.setItem('user_status', JSON.stringify(userStatus))
    }

    if (!userStatus?.isSandbox) {
      showModal.value = true;
    } else {
      router.push('/dashboard');
    }

  } catch (error: any) {
    console.error('Error:', error.data || error.message)
    toast.error(error.data?.message || 'User not Found. Please try again.')
  }
}
</script>

<template>
  <div class="min-h-screen flex items-center justify-center bg-gray-100">
    <div class="bg-white shadow-lg rounded-lg p-6 w-full max-w-xl text-center">
      <!-- Logo -->
      <div class="flex justify-center mb-4">
        <img src="/assets/images/logo.png" alt="Logo" class="h-10" />
      </div>

      <!-- Heading -->
      <h2 class="text-xl mb-2">🎉 Welcome To DARTCLOUDFUNCTIONS! 🎉</h2>
      <p class="text-gray-600 text-sm mb-4">
        You’ve unlocked the ultimate toolkit! ✨ Here’s what you can do now.
      </p>

      <!-- Features -->
      <div class="text-left border border-gray-200 rounded-md p-4 mb-4">
        <p class=" text-gray-600 text-sm mb-2">Features:</p>
        <!-- Your SVG List goes here -->
      </div>

      <!-- Button to Open Modal -->
      <button @click="openModal"
        class="w-full bg-[#42489E] hover:bg-[#353A89] text-white py-2 rounded-md transition duration-150">
        Get Started
      </button>
    </div>

    <!-- Modal -->
    <div v-if="showModal" class="fixed inset-0 bg-black bg-opacity-50 flex items-center justify-center z-50">
      <div class="bg-white rounded-lg shadow-xl p-6 max-w-lg w-full">
        <div class="flex justify-center mb-4">
          <img src="/assets/images/logo.png" alt="Logo" class="h-10" />
        </div>

        <h2 class="text-xl text-center mb-2">
          🎉 Let’s Start By Creating Your first Project 🎉
        </h2>
        <form @submit.prevent="onSubmit">
            <div class="mt-3">
            <label class="block font-medium">
                Name <span class="text-[#E93544] font-medium">*</span>
            </label>
            <input v-model="form.name"
                class="w-full border rounded-[8px] px-3 py-2 text-gray-700 focus:outline-none focus:ring-0 focus:border-gray-300"
                placeholder="Enter name" />
            </div>

            <div class="mt-3">
            <label class="block font-medium">
                Description <span class="text-red-500 font-medium">*</span>
            </label>
            <textarea v-model="form.description"
                class="w-full border rounded-[8px] px-3 py-2 focus:outline-none focus:ring-0 focus:border-gray-300"
                placeholder="Message..." maxlength="400"></textarea>
            </div>

            <div class="mt-3 w-full">
                <button type="submit" class="px-4 py-2 w-full rounded-[8px] transition duration-150 bg-[#42489E] text-white hover:bg-[#353A89]">
                Create
                </button>
            </div>
         </form>
      </div>
    </div>
  </div>
</template>