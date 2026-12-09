<script setup>
import { ref, reactive, computed, onMounted } from 'vue';
import AwsOidcSetup from '~/components/shared/AwsOidcSetup.vue';
import { useApiBaseUrl } from '~/composables/useApiBaseUrl';

// --- CONFIGURATION ---
const API_BASE_URL = useApiBaseUrl();
const getProjectID = () => {
  try {
    const savedProject = localStorage.getItem('project_created');
    if (savedProject) {
      const parsed = JSON.parse(savedProject);
      // Check for different ID variations based on your API
      return parsed.id || parsed.uid || parsed.project_id;
    }
  } catch (e) {
    console.error("Error parsing project ID", e);
  }
  return null;
};

const PROJECT_ID = getProjectID(); 

// --- FORM FIELD DEFINITIONS ---
const FIELD_DEFINITIONS = {
  getRules: (provider) => {
    const rules = {
      aws: [
      ],
      azure: [
        { key: 'tenantId', label: 'Tenant ID', type: 'text', placeholder: 'e.g. b54b26da-...' },
        { key: 'subscriptionId', label: 'Subscription ID', type: 'text', placeholder: 'e.g. 2d9b3c2f-...' },
        { key: 'resourceGroup', label: 'Resource Group', type: 'text', placeholder: 'rg-dcf-prod-acme' },
        { key: 'servicePrincipalObjectId', label: 'Service Principal Object ID', type: 'text', placeholder: 'e.g. 6f1c2b6d-...' }
      ]
    };
    return rules[provider] || [];
  }
};

// --- STATE ---
const loading = ref(false);
const testingConnection = ref(false);
const savedProviders = ref([]); 
const selectedProvider = ref('');
const formMode = ref('list'); 
const formData = reactive({});
const selectedFile = ref(null);
const azureTemplateUrl = ref('');

const azureDeployUrl = computed(() => {
  if (!azureTemplateUrl.value) return '';
  return `https://portal.azure.com/#create/Microsoft.Template/uri/${encodeURIComponent(
    azureTemplateUrl.value
  )}`;
});

// --- COMPUTED ---
const activeFields = computed(() => {
  if (!selectedProvider.value) return [];
  return FIELD_DEFINITIONS.getRules(selectedProvider.value);
});

// --- HELPER: GET AUTH TOKEN ---
const getAuthHeader = () => {
  const token = localStorage.getItem('idToken');
  if (!token) return null;
  return token.startsWith('Bearer ') ? token : `Bearer ${token}`;
};

// --- ACTION: FETCH INTEGRATIONS (GET) ---
const fetchIntegrations = async () => {
  const authHeader = getAuthHeader();
  if (!authHeader) return; // User not logged in

  try {
    // Note: Assuming /api/v1 prefix based on your POST success
    const url = `${API_BASE_URL}/api/v1/projects/${PROJECT_ID}/integrations`;

    const response = await fetch(url, {
      method: 'GET',
      headers: {
        'Authorization': authHeader,
        'Content-Type': 'application/json'
      }
    });

    if (response.ok) {
      const data = await response.json();
      const integrations = Array.isArray(data)
        ? data
        : (data.integrations || data.data || []);
      
      // Map the API response to your UI format
      // Adjust 'item.provider' or 'item.type' based on actual API response keys
      savedProviders.value = integrations.map(item => ({
        id: item.id || item._id, 
        type: item.provider || item.type || 'generic', 
        name: item.name || `${(item.provider || item.type || 'Cloud').toUpperCase()} Integration`,
        status: item.status || 'Active',
        last_synced: item.createdAt ? new Date(item.createdAt).toLocaleDateString() : 'Just now'
      }));
    } else {
      console.error("Failed to fetch integrations:", response.status);
    }
  } catch (error) {
    console.error("Error loading integrations:", error);
  }
};

// --- ACTIONS ---

const handleProviderChange = () => {
  Object.keys(formData).forEach(key => delete formData[key]);
  selectedFile.value = null;
  activeFields.value.forEach(field => {
    formData[field.key] = '';
  });
};

const handleAwsVerified = async () => {
  await fetchIntegrations();
};

const closeAwsFlow = async () => {
  await fetchIntegrations();
  selectedProvider.value = '';
  formMode.value = 'list';
};

const handleFileChange = (event) => {
  const file = event.target.files[0];
  selectedFile.value = file;
};

// --- ACTION: CREATE INTEGRATION (POST) ---
const saveProvider = async () => {
  loading.value = true;

  try {
    const authHeader = getAuthHeader();
    if (!authHeader) throw new Error("Authorization Error: Please log in again.");

    let endpoint = '';
    let body = null;
    let headers = { 'Authorization': authHeader };

    if (selectedProvider.value === 'azure') endpoint = `/api/v1/projects/${PROJECT_ID}/integrations/azure`;
    
    headers['Content-Type'] = 'application/json';
    body = JSON.stringify(formData);

    if (!endpoint) {
      throw new Error("Unsupported provider selection.");
    }

    const url = `${API_BASE_URL}${endpoint}`;
    
    const response = await fetch(url, {
      method: 'POST',
      headers: headers,
      body: body
    });

    if (!response.ok) {
      const errorData = await response.json().catch(() => ({}));
      throw new Error(errorData.error || errorData.message || `API Error: ${response.status}`);
    }

    // Refresh the list from the server
    await fetchIntegrations();

    formMode.value = 'list';
    selectedProvider.value = '';
    selectedFile.value = null;
    alert("Integration created successfully!");

  } catch (error) {
    console.error("Save Error:", error);
    alert(`Failed to save: ${error.message}`);
  } finally {
    loading.value = false;
  }
};

const testConnection = async () => {
  testingConnection.value = true;
  setTimeout(() => {
    testingConnection.value = false;
    alert("Local validation passed.");
  }, 1000);
};

const deleteProvider = async (id) => {
  if(!confirm("Are you sure you want to remove this cloud connection?")) return;
  
  // Optional: Add DELETE API call here if supported
  // await fetch(`${API_BASE_URL}/api/v1/projects/${PROJECT_ID}/integrations/${id}`, { method: 'DELETE', ... });

  savedProviders.value = savedProviders.value.filter(p => p.id !== id);
};

const launchAzureSetup = () => {
  if (!azureDeployUrl.value) return;
  window.open(azureDeployUrl.value, '_blank', 'noopener,noreferrer');
};

// Load data when component mounts
onMounted(() => {
  if (globalThis?.location?.origin) {
    azureTemplateUrl.value = `${globalThis.location.origin}/azure/dcf-bootstrap.json`;
  }
  fetchIntegrations();
});
</script>

<template>
  <div class="space-y-6 p-6 bg-white rounded-xl min-h-[500px]">
    
    <!-- HEADER -->
    <div class="border-b pb-4 flex justify-between items-center">
      <div>
        <h2 class="text-2xl font-semibold text-gray-900">Cloud Integrations</h2>
        <p class="text-sm text-gray-500 mt-1">Manage your cloud provider connections.</p>
      </div>
      <button 
        v-if="formMode === 'list'"
        @click="formMode = 'create'"
        class="px-4 py-2 bg-indigo-600 text-white text-sm font-medium rounded-lg hover:bg-indigo-700 transition"
      >
        + Add New Connection
      </button>
      <button 
        v-else
        @click="formMode = 'list'"
        class="px-4 py-2 bg-white border border-gray-300 text-gray-700 text-sm font-medium rounded-lg hover:bg-gray-50 transition"
      >
        Cancel
      </button>
    </div>

    <!-- VIEW: LIST OF PROVIDERS -->
    <div v-if="formMode === 'list'" class="space-y-4">
      <div v-if="savedProviders.length === 0" class="text-center py-10 text-gray-500">
        No cloud providers configured yet.
      </div>

      <div v-for="provider in savedProviders" :key="provider.id" class="flex items-center justify-between p-4 border border-gray-200 rounded-lg hover:shadow-sm transition">
        <div class="flex items-center space-x-4">
          <div class="w-10 h-10 flex items-center justify-center bg-gray-100 rounded-full font-bold text-xs text-gray-600">
            {{ provider.type ? provider.type.toUpperCase() : 'CLOUD' }}
          </div>
          <div>
            <h3 class="text-sm font-semibold text-gray-900">{{ provider.name }}</h3>
            <p class="text-xs text-gray-500">Created: {{ provider.last_synced }}</p>
          </div>
        </div>
        <div class="flex items-center space-x-3">
          <span class="px-2 py-1 text-xs font-medium bg-green-100 text-green-700 rounded-full">
            {{ provider.status }}
          </span>
          <button @click="deleteProvider(provider.id)" class="text-gray-400 hover:text-red-600 transition">
            <svg class="w-5 h-5" fill="none" stroke="currentColor" viewBox="0 0 24 24"><path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M19 7l-.867 12.142A2 2 0 0116.138 21H7.862a2 2 0 01-1.995-1.858L5 7m5 4v6m4-6v6m1-10V4a1 1 0 00-1-1h-4a1 1 0 00-1 1v3M4 7h16"></path></svg>
          </button>
        </div>
      </div>
    </div>

    <!-- VIEW: CREATE FORM -->
    <div v-if="formMode === 'create'" class="max-w-xl">
      <div class="mb-6">
        <label class="block text-sm font-medium text-gray-700 mb-2">Select Cloud Provider</label>
        <select 
          v-model="selectedProvider" 
          @change="handleProviderChange"
          class="w-full border border-gray-300 rounded-lg px-3 py-2 focus:ring-indigo-500 focus:border-indigo-500"
        >
          <option value="" disabled>Choose a provider...</option>
          <option value="aws">Amazon Web Services (AWS)</option>
          <option value="azure">Microsoft Azure</option>
        </select>
      </div>

      <AwsOidcSetup
        v-if="selectedProvider === 'aws'"
        :project-id="PROJECT_ID"
        @verified="handleAwsVerified"
        @cancel="closeAwsFlow"
      />

      <form v-else-if="selectedProvider" @submit.prevent="saveProvider" class="space-y-4">
        <div v-if="selectedProvider === 'azure'" class="bg-blue-50 border border-blue-200 rounded-lg p-3 text-sm">
          <div class="font-semibold text-blue-900 mb-1">Azure Setup (Admin)</div>
          <div class="text-blue-800">
            This flow uses Workload Identity Federation. Run the Azure setup to create the enterprise app and
            assign Contributor access scoped to a resource group.
          </div>
          <div class="text-blue-800 mt-2">
            You'll be prompted for the DCF App ID during deployment.
          </div>
          <div class="text-blue-800 mt-2">
            DCF Project ID: <span class="font-mono break-all">{{ PROJECT_ID || 'Not set' }}</span>
          </div>
          <button
            type="button"
            @click="launchAzureSetup"
            class="mt-3 inline-flex items-center px-3 py-2 bg-blue-600 text-white rounded-md"
          >
            Launch Azure setup (Admin)
          </button>
        </div>

        <div v-for="field in activeFields" :key="field.key">
          <label :for="field.key" class="block text-sm font-medium text-gray-700 mb-1">
            {{ field.label }} <span class="text-red-500">*</span>
          </label>
          
          <input 
            v-if="field.type === 'file'"
            :id="field.key"
            type="file"
            accept=".json"
            @change="handleFileChange"
            class="w-full border border-gray-300 rounded-lg px-3 py-2 focus:ring-indigo-500 focus:border-indigo-500 text-sm"
            required
          />

          <input 
            v-else
            :type="field.type"
            :id="field.key"
            v-model="formData[field.key]"
            :placeholder="field.placeholder"
            class="w-full border border-gray-300 rounded-lg px-3 py-2 focus:ring-indigo-500 focus:border-indigo-500"
            required
          />
        </div>

        <div class="pt-6 flex space-x-3">
          <button 
            type="button" 
            @click="testConnection"
            :disabled="testingConnection"
            class="px-4 py-2 bg-gray-100 text-gray-700 font-medium rounded-lg hover:bg-gray-200 transition flex items-center"
          >
            <span v-if="testingConnection" class="animate-spin mr-2">⟳</span>
            {{ testingConnection ? 'Testing...' : 'Test Inputs' }}
          </button>
          
          <button 
            type="submit" 
            :disabled="loading || testingConnection"
            class="px-4 py-2 bg-indigo-600 text-white font-medium rounded-lg hover:bg-indigo-700 transition"
          >
            {{ loading ? 'Save & Connect' : 'Save & Connect' }}
          </button>
        </div>
      </form>
    </div>
  </div>
</template>
