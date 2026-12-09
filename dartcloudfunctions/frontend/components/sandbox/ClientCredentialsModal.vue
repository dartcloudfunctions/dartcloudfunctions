<template>
  <div class="bg-white rounded-xl shadow-2xl overflow-hidden max-w-lg w-full">
    // Header
    <div class="p-6 border-b">
      <div class="flex justify-between items-start">
        <h3 class="text-xl font-semibold text-gray-900">Client Credentials</h3>
        <button class="text-gray-400 hover:text-gray-600 transition" @click="$emit('close')">
          <svg class="w-6 h-6" fill="none" stroke="currentColor" viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg"><path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M6 18L18 6M6 6l12 12"></path></svg>
        </button>
      </div>
      <p class="text-xs text-gray-600 mt-1">Your OAuth2 client "p-client" has been created successfully</p>
    </div>

    <div class="p-6 space-y-6">
      
      <div class="p-4 rounded-lg border border-yellow-400 bg-yellow-50 text-sm space-y-2 relative">
        <button class="absolute top-2 right-2 text-yellow-600">
            <svg class="w-4 h-4" fill="none" stroke="currentColor" viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg"><path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M6 18L18 6M6 6l12 12"></path></svg>
        </button>

        <div class="flex items-start space-x-3">
            <svg class="w-5 h-5 text-yellow-500 mt-0.5" fill="currentColor" viewBox="0 0 20 20" xmlns="http://www.w3.org/2000/svg"><path fill-rule="evenodd" d="M8.257 3.099c.765-1.364 2.656-1.364 3.421 0l.704 1.259a1 1 0 01-.861 1.5H8.414a1 1 0 01-.861-1.5l.704-1.259zM10 18a8 8 0 100-16 8 8 0 000 16zm-1-7a1 1 0 011-1h.01a1 1 0 011 1v4a1 1 0 01-1 1h-.01a1 1 0 01-1-1v-4z" clip-rule="evenodd"></path></svg>
            
            <div>
                <p class="font-bold text-gray-900">Save your client secret now</p>
                <p class="text-gray-600">The client secret will not be shown again for security reasons. Make sure to save it in a secure location.</p>
            </div>
        </div>
      </div>

      <div>
        <label for="client-name" class="block text-sm font-medium text-gray-700">Client Name:</label>
        <div class="relative mt-1">
          <input 
            type="text" 
            id="client-name" 
            value="client_vrzepxoim"
            readonly
            class="w-full px-4 py-2 border border-gray-300 rounded-lg shadow-sm bg-gray-50 text-gray-900 focus:ring-0 cursor-default"
          >
          <button class="absolute right-0 top-0 h-full flex items-center pr-3 text-sm font-medium text-gray-500 hover:text-indigo-600 space-x-1">
            <svg class="w-4 h-4" fill="none" stroke="currentColor" viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg"><path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M8 16H6a2 2 0 01-2-2V6a2 2 0 012-2h8a2 2 0 012 2v2m-6 12h2a2 2 0 002-2v-8a2 2 0 00-2-2h-2a2 2 0 00-2 2v8a2 2 0 002 2z"></path></svg>
            <span>Copy</span>
          </button>
        </div>
      </div>

      <div>
        <label for="client-secret" class="block text-sm font-medium text-gray-700">Client Secret Code:</label>
        <div class="relative mt-1">
          <input 
            type="text" 
            id="client-secret" 
            value="secret_06mfej4f12pw"
            readonly
            class="w-full px-4 py-2 border border-gray-300 rounded-lg shadow-sm bg-gray-50 text-gray-900 focus:ring-0 cursor-default"
          >
          <button class="absolute right-0 top-0 h-full flex items-center pr-3 text-sm font-medium text-gray-500 hover:text-indigo-600 space-x-1">
            <svg class="w-4 h-4" fill="none" stroke="currentColor" viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg"><path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M8 16H6a2 2 0 01-2-2V6a2 2 0 012-2h8a2 2 0 012 2v2m-6 12h2a2 2 0 002-2v-8a2 2 0 00-2-2h-2a2 2 0 00-2 2v8a2 2 0 002 2z"></path></svg>
            <span>Copy</span>
          </button>
        </div>
      </div>
    </div>

    <div class="p-4 border-t bg-gray-50">
      <button 
        class="w-full px-4 py-2 text-white font-semibold rounded-lg shadow-md transition duration-150"
        style="background-color: #5551B5;"
        @click="$emit('close')"
      >
        Continue
      </button>
    </div>
  </div>
</template>

<script setup>
const emit = defineEmits(['close']);
</script>