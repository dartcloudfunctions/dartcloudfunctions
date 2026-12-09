<script setup>
import { ref, reactive } from 'vue';
import axios from 'axios';
import { useApiBaseUrl } from '~/composables/useApiBaseUrl';

// --- Configuration ---
const API_BASE_URL = useApiBaseUrl();

// --- State ---
const loading = ref(false);

const form = reactive({
  include_functions: true,
  include_users: false,
  include_sdk_settings: true,
  format: 'csv',       // Default value (lowercase for UI logic)
  frequency: 'weekly'  // Default value
});

// --- API Action ---
const triggerDataExport = async () => {
  loading.value = true;
  const token = localStorage.getItem('idToken');

  try {
    // 1. Prepare Payload
    // Note: Converting values to UPPERCASE to match your Postman screenshot example ("CSV", "WEEKLY")
    const payload = {
      include_functions: form.include_functions,
      include_users: form.include_users,
      include_sdk_settings: form.include_sdk_settings,
      format: form.format.toUpperCase(), 
      frequency: form.frequency.toUpperCase()
    };

    // 2. Make Request
    const response = await axios.post(`${API_BASE_URL}/api/v1/export/trigger`, payload, {
      headers: {
        'Content-Type': 'application/json',
        'Authorization': `Bearer ${token}`
      }
    });

    // 3. Handle File Download
    // Since the API returns the data directly (text/csv or json), we create a blob and download it.
    const blob = new Blob([response.data], { type: 'text/plain' });
    const url = window.URL.createObjectURL(blob);
    const link = document.createElement('a');
    link.href = url;
    
    // Set file name based on format
    const timestamp = new Date().toISOString().slice(0, 10);
    link.setAttribute('download', `export_${timestamp}.${form.format}`);
    
    document.body.appendChild(link);
    link.click();
    
    // Cleanup
    document.body.removeChild(link);
    window.URL.revokeObjectURL(url);

    alert('Export successful! Your download should start shortly.');

  } catch (error) {
    console.error('Export failed:', error);
    alert('Failed to trigger export.');
  } finally {
    loading.value = false;
  }
};
</script>

<template>
  <div class="space-y-8 p-6 bg-white rounded-xl">
    
    <div class="border-b pb-4">
      <h2 class="text-2xl font-semibold text-gray-900">Export & Backups</h2>
    </div>

    <section class="space-y-4">
      <h3 class="text-lg font-medium text-gray-900">Export</h3>
      
      <div class="space-y-3">
        <!-- Functions Checkbox -->
        <div class="flex items-center">
          <input 
            id="export-functions" 
            type="checkbox" 
            v-model="form.include_functions"
            class="h-4 w-4 text-indigo-600 border-gray-300 rounded focus:ring-indigo-500"
          >
          <label for="export-functions" class="ml-3 text-base text-gray-700">Functions</label>
        </div>

        <!-- Users Checkbox -->
        <div class="flex items-center">
          <input 
            id="export-users" 
            type="checkbox" 
            v-model="form.include_users"
            class="h-4 w-4 text-indigo-600 border-gray-300 rounded focus:ring-indigo-500"
          >
          <label for="export-users" class="ml-3 text-base text-gray-700">Users</label>
        </div>

        <!-- SDK Settings Checkbox -->
        <div class="flex items-center">
          <input 
            id="export-sdk-settings" 
            type="checkbox" 
            v-model="form.include_sdk_settings"
            class="h-4 w-4 text-indigo-600 border-gray-300 rounded focus:ring-indigo-500"
          >
          <label for="export-sdk-settings" class="ml-3 text-base text-gray-700">SDK settings</label>
        </div>
      </div>
    </section>
    
    <hr class="border-gray-200">

    <section class="space-y-3">
      <div class="flex items-center space-x-2">
        <label for="export-formats" class="text-lg font-medium text-gray-900">Export formats</label>
        <span title="Choose the file format for your export.">
            <svg class="w-4 h-4 text-gray-400" fill="none" stroke="currentColor" viewBox="0 0 24 24"><path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M13 16h-1v-4h-1m1-4h.01M21 12a9 9 0 11-18 0 9 9 0 0118 0z"></path></svg>
        </span>
      </div>

      <div>
        <!-- Format Select -->
        <select 
          id="export-formats" 
          v-model="form.format"
          class="w-full px-4 py-2 border border-gray-300 rounded-lg shadow-sm bg-white text-gray-700 focus:ring-indigo-500 focus:border-indigo-500"
        >
          <option value="csv">CSV</option>
          <option value="json">JSON</option>
          <option value="xml">XML</option>
        </select>
      </div>
    </section>

    <section class="space-y-3">
      <div class="flex items-center space-x-2">
        <label for="backup-frequency" class="text-lg font-medium text-gray-900">Backup frequency</label>
        <span title="Set how often automatic backups should occur.">
            <svg class="w-4 h-4 text-gray-400" fill="none" stroke="currentColor" viewBox="0 0 24 24"><path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M13 16h-1v-4h-1m1-4h.01M21 12a9 9 0 11-18 0 9 9 0 0118 0z"></path></svg>
        </span>
      </div>

      <div>
        <!-- Frequency Select -->
        <select 
          id="backup-frequency" 
          v-model="form.frequency"
          class="w-full px-4 py-2 border border-gray-300 rounded-lg shadow-sm bg-white text-gray-700 focus:ring-indigo-500 focus:border-indigo-500"
        >
          <option value="weekly">Weekly</option>
          <option value="daily">Daily</option>
          <option value="monthly">Monthly</option>
        </select>
      </div>
    </section>

    <div class="pt-4">
      <button 
        @click="triggerDataExport"
        :disabled="loading"
        class="w-full px-4 py-2 bg-gray-100 text-gray-600 font-semibold border border-gray-300 rounded-lg shadow-md hover:bg-gray-200 transition duration-150 disabled:opacity-50 disabled:cursor-not-allowed"
      >
        {{ loading ? 'Processing...' : 'Request full org backup' }}
      </button>
    </div>
  </div>
</template>
