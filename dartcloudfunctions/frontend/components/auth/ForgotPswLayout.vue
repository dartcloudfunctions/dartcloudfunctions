<script setup>
import { ref } from 'vue';

// Define emits to communicate with the parent page
const emit = defineEmits(['go-back', 'send-reset']);

const email = ref('');
const loading = ref(false);
const errorMessage = ref('');

function handleSubmit() {
  errorMessage.value = '';
  
  if (!email.value) {
    errorMessage.value = 'Email is required';
    return;
  }
  
  // Basic email validation
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email.value)) {
    errorMessage.value = 'Please enter a valid email address';
    return;
  }

  loading.value = true;

  // 1. Emit the email to parent (Parent handles API & Green Toast)
  emit('send-reset', email.value);
  
  // 2. Wait 5 seconds, then automatically go back to Login page
  setTimeout(() => { 
    loading.value = false;
    emit('go-back'); 
  }, 5000);
}

function clearError() {
  errorMessage.value = '';
}
</script>

<template>
  <div class="w-full max-w-[560px] mx-auto flex flex-col items-start">
    
    <!-- 1. ICON CIRCLE (Updated to have a "Cover" / Double Circle) -->
    <div class="w-full flex justify-start mb-6 mt-4">
      <!-- Outer Ring -->
      <div class="p-3 bg-[#F2F4F7] rounded-full">
        <!-- Inner White Circle -->
        <div class="h-16 w-16 bg-white rounded-full flex items-center justify-center shadow-sm">
          <!-- User Icon -->
          <svg width="27" height="24" viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg">
            <path d="M20 21V19C20 17.9391 19.5786 16.9217 18.8284 16.1716C18.0783 15.4214 17.0609 15 16 15H8C6.93913 15 5.92172 15.4214 5.17157 16.1716C4.42143 16.9217 4 17.9391 4 19V21" stroke="#344054" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/>
            <path d="M12 11C14.2091 11 16 9.20914 16 7C16 4.79086 14.2091 3 12 3C9.79086 3 8 4.79086 8 7C8 9.20914 9.79086 11 12 11Z" stroke="#344054" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/>
          </svg>
        </div>
      </div>
    </div>

    <!-- 2. HEADINGS -->
    <div class="w-full text-left mb-8">
      <h2 class="text-[30px] font-semibold text-gray-900 mb-2">Forgot Password?</h2>
      <p class="text-gray-500 text-sm">No worries, we'll send you reset instructions.</p>
    </div>

    <!-- 3. FORM -->
    <form @submit.prevent="handleSubmit" class="w-full space-y-6">
      
      <!-- Email Input -->
      <div class="w-full">
        <label class="block text-sm font-medium text-gray-700 mb-1">
          Email Address <span class="text-red-500">*</span>
        </label>
        <div class="relative">
          <!-- Mail Icon -->
          <div class="absolute inset-y-0 left-0 pl-3 flex items-center pointer-events-none">
            <svg width="20" height="20" viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg">
              <path d="M20 4H4C2.9 4 2.01 4.9 2.01 6L2 18C2 19.1 2.9 20 4 20H20C21.1 20 22 19.1 22 18V6C22 4.9 21.1 4 20 4ZM20 8L12 13L4 8V6L12 11L20 6V8Z" fill="#9CA3AF"/>
            </svg>
          </div>
          <!-- Input Field -->
          <input 
            v-model="email" 
            @input="clearError"
            type="email" 
            placeholder="hello@alignui.com" 
            class="block w-full pl-10 pr-3 py-3 border border-gray-300 rounded-lg leading-5 bg-white placeholder-gray-400 focus:outline-none focus:ring-1 focus:ring-[#42489E] focus:border-[#42489E] sm:text-sm transition duration-150 ease-in-out"
          />
        </div>
        <!-- Inline Error Message -->
        <p v-if="errorMessage" class="mt-2 text-sm text-red-600">
          {{ errorMessage }}
        </p>
      </div>

      <!-- Reset Button -->
      <button 
        type="submit" 
        :disabled="loading"
        class="w-full flex justify-center py-3 px-4 border border-transparent rounded-lg shadow-sm text-sm font-medium text-white bg-[#42489E] hover:bg-[#373c89] focus:outline-none focus:ring-2 focus:ring-offset-2 focus:ring-[#42489E] transition-colors disabled:opacity-70 disabled:cursor-not-allowed"
      >
        {{ loading ? 'Sending...' : 'Reset Password' }}
      </button>

      <!-- Back to Login Link -->
      <div class="flex justify-center mt-6">
        <button 
          type="button" 
          @click="emit('go-back')" 
          class="flex items-center text-sm text-gray-500 hover:text-gray-900 transition-colors"
        >
          <svg class="mr-2 h-4 w-4" fill="none" stroke="currentColor" viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">
            <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M10 19l-7-7m0 0l7-7m-7 7h18"></path>
          </svg>
          Back to login page
        </button>
      </div>

    </form>
  </div>
</template>