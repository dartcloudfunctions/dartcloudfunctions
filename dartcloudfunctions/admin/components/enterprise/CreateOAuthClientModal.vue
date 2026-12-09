<script setup>
import { ref } from 'vue';

const emit = defineEmits(['close', 'create-client']);

const clientName = ref('');
const dateValue = ref('2026-02-12'); // Initial value for the date picker
const clientNameError = ref('');

const scopeRead = ref(false);
const scopeWrite = ref(false);
const scopeEvaluate = ref(false);
const scopeError = ref('');

const validateAndCreate = () => {
    clientNameError.value = '';
    scopeError.value = '';
    let isValid = true;

    if (!clientName.value.trim()) {
        clientNameError.value = 'Client Name is required.';
        isValid = false;
    }

    if (!scopeRead.value && !scopeWrite.value && !scopeEvaluate.value) {
        scopeError.value = 'At least one Scope must be selected.';
        isValid = false;
    }

    if (isValid) {
        const capturedDate = dateValue.value;
        
        const scopes = [];
        if (scopeRead.value) scopes.push('read');
        if (scopeWrite.value) scopes.push('write');
        if (scopeEvaluate.value) scopes.push('evaluate');

        // Pass the captured data back to the parent
        emit('create-client', {
            name: clientName.value.trim(),
            date: capturedDate, 
            scopes: scopes.map(s => `flags:${s}`).join(', ') 
        });
    }
};
</script>

<template>
  <div class="bg-white rounded-xl shadow-2xl overflow-hidden max-w-lg w-full">
    
    <div class="flex justify-between items-center p-6 border-b">
      <h3 class="text-xl font-semibold text-gray-900">Create OAuth2 Client</h3>
      <button class="text-gray-400 hover:text-gray-600 transition" @click="$emit('close')">
        <svg class="w-6 h-6" fill="none" stroke="currentColor" viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg"><path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M6 18L18 6M6 6l12 12"></path></svg>
      </button>
    </div>

    <div class="p-6 space-y-6">
      
      <div>
        <label for="client-name" class="block text-sm font-medium text-gray-900">
          Client Name: <span class="text-red-500">*</span>
        </label>
        <input 
          type="text" 
          id="client-name" 
          placeholder="Enter name" 
          v-model="clientName"
          :class="['mt-1 w-full px-4 py-2 border rounded-lg shadow-sm focus:ring-indigo-500 text-gray-700', 
                   clientNameError ? 'border-red-500 focus:border-red-500' : 'border-gray-300 focus:border-indigo-500']"
        >
        <p v-if="clientNameError" class="mt-1 text-sm text-red-600">{{ clientNameError }}</p>
      </div>

      <div :class="['space-y-4', scopeError ? 'border p-3 rounded-lg border-red-300' : '']">
        <label class="block text-sm font-medium text-gray-900">
          Scope <span class="text-red-500">*</span>
        </label>
        
        <div class="space-y-2">
          <div class="flex items-center">
            <input id="scope-read" type="checkbox" v-model="scopeRead" class="h-4 w-4 text-indigo-600 border-gray-300 rounded focus:ring-indigo-500">
            <label for="scope-read" class="ml-3 text-sm text-gray-700">Functions:read</label>
          </div>
          <div class="flex items-center">
            <input id="scope-write" type="checkbox" v-model="scopeWrite" class="h-4 w-4 text-indigo-600 border-gray-300 rounded focus:ring-indigo-500">
            <label for="scope-write" class="ml-3 text-sm text-gray-700">Functions:write</label>
          </div>
          <div class="flex items-center">
            <input id="scope-evaluate" type="checkbox" v-model="scopeEvaluate" class="h-4 w-4 text-indigo-600 border-gray-300 rounded focus:ring-indigo-500">
            <label for="scope-evaluate" class="ml-3 text-sm text-gray-700">Functions:evaluate</label>
          </div>
        </div>
        <p v-if="scopeError" class="mt-1 text-sm text-red-600">{{ scopeError }}</p>
      </div>

      <div class="space-y-2">
        <div class="flex items-center space-x-2">
          <label for="date-input" class="text-sm font-medium text-gray-900">Date</label>
          <span title="Select the expiration date for the client.">
            <svg class="w-4 h-4 text-gray-600" fill="currentColor" viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">
                <path d="M11.5,17h1v-4h-1V17z M12,2C6.48,2,2,6.48,2,12s4.48,10,10,10s10-4.48,10-10S17.52,2,12,2z M12,20c-4.41,0-8-3.59-8-8 c0-4.41,3.59-8,8-8s8,3.59,8,8C20,16.41,16.41,20,12,20z M12,10c-0.55,0-1,0.45-1,1v5c0,0.55,0.45,1,1,1s1-0.45,1-1v-5 C13,10.45,12.55,10,12,10z"/>
            </svg>
          </span>
        </div>

        <div class="relative">
          <input 
            type="date" 
            id="date-input"
            v-model="dateValue"
            class="w-full px-4 py-2 border border-gray-300 rounded-lg shadow-sm bg-white text-gray-700 focus:ring-indigo-500 focus:border-indigo-500 appearance-none"
          >
        </div>
      </div>
    </div>

    <div class="flex justify-end space-x-4 p-4 border-t bg-gray-50">
      
      <button 
        class="px-5 py-2 border border-gray-300 text-gray-700 bg-white rounded-lg font-semibold hover:bg-gray-100 transition duration-150"
        @click="$emit('close')"
      >
        Cancel
      </button>

      <button 
        class="px-5 py-2 text-white font-semibold rounded-lg shadow-md transition duration-150"
        style="background-color: #5551B5;"
        @click="validateAndCreate" 
      >
        Create Client
      </button>
    </div>
  </div>
</template>