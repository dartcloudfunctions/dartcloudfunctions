<script setup>
import { ref } from 'vue';

const selectedFunction = ref('');
const startDate = ref('');
const endDate = ref('');

const searchLogs = () => {
  console.log('Searching logs for:', selectedFunction.value, startDate.value, endDate.value);
};
</script>

<template>
  <div class="p-6 bg-white shadow-md rounded-lg grid grid-cols-2 gap-6">
    <!-- Left Panel -->
    <div>
      <h2 class="text-xl font-semibold text-gray-800">Logs</h2>
      <p class="text-gray-500">See your functions logs.</p>

      <div class="mt-4">
        <label class="block text-gray-600 mb-2">Select function</label>
        <select v-model="selectedFunction" class="w-full p-2 border rounded-lg bg-gray-50">
          <option value="">Function Name</option>
          <option value="function1">Function 1</option>
          <option value="function2">Function 2</option>
        </select>
      </div>

      <div class="mt-4">
        <label class="block text-gray-600 mb-2">Start Date</label>
        <input type="date" v-model="startDate" class="w-full p-2 border rounded-lg bg-gray-50" />
      </div>

      <div class="mt-4">
        <label class="block text-gray-600 mb-2">End Date</label>
        <input type="date" v-model="endDate" class="w-full p-2 border rounded-lg bg-gray-50" />
      </div>

      <button @click="searchLogs" class="mt-4 px-4 py-2 bg-[#42489E] text-white rounded-lg w-full">
        Search logs
      </button>
    </div>

    <!-- Right Panel -->
    <div>
      <h3 class="text-lg font-semibold text-gray-800">Preview</h3>
      <p class="text-gray-500 mb-4">Preview logs</p>

      <div class="bg-gray-100 p-4 rounded-lg">
        <pre class="text-sm text-gray-700"> code here function(something){}
            // code code text sample
        </pre>
      </div>
    </div>
  </div>
</template>
