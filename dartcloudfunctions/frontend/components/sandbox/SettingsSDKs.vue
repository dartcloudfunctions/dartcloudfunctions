<script setup>
import { ref, onMounted, watch } from 'vue';
import { defineAsyncComponent } from 'vue';

const isCreateModalOpen = ref(false);
const isSuccessModalOpen = ref(false); 

// 1. Clients array starts empty.
const clients = ref([]); 
const hasClients = ref(false); 

// Temporary store for data passed from the creation form
const newClientData = ref({}); 

// --- PERSISTENCE LOGIC START ---
const STORAGE_KEY = 'oauthClients'; // Key used in Local Storage

onMounted(() => {
    const savedClients = localStorage.getItem(STORAGE_KEY);
    if (savedClients) {
        try {
            clients.value = JSON.parse(savedClients);
            hasClients.value = clients.value.length > 0; 
        } catch (e) {
            console.error("Error loading saved client data:", e);
        }
    }
});

watch(clients, (newClients) => {
    localStorage.setItem(STORAGE_KEY, JSON.stringify(newClients));
}, { deep: true });
// --- PERSISTENCE LOGIC END ---

const CreateOAuthClientModal = defineAsyncComponent(() => import('./CreateOAuthClientModal.vue'));
const ClientCredentialsModal = defineAsyncComponent(() => import('./ClientCredentialsModal.vue')); 

const closeCreateModal = () => {
    isCreateModalOpen.value = false;
};

// 2. DATA CAPTURE: Captures data from the form and stores it temporarily
const handleCreateClient = (data) => {
    isCreateModalOpen.value = false;
    newClientData.value = {
        ...data,
        id: Date.now() // Ensure unique ID
    };
    isSuccessModalOpen.value = true;
};

// 3. FINAL SAVE: Closes success modal and adds the client data to the list
const closeSuccessModal = () => {
    isSuccessModalOpen.value = false;
    
    if (newClientData.value.name) {
        // Add the new client data to the permanent list
        clients.value.push(newClientData.value); 
        hasClients.value = true; // Show the table
    }

    // Clear temporary data
    newClientData.value = {}; 
};
</script>

<template>
  <div class="space-y-6 p-6 bg-white rounded-xl">
    
    <h3 class="text-xl font-medium text-gray-900">OAuth2</h3>

    <div class="flex justify-between items-center">
      <h4 class="text-lg font-medium text-gray-900">OAuth2 Clients</h4>
      
      <div class="flex space-x-4 items-center">
        <div class="relative">
          <input 
            type="text" 
            placeholder="Search clients..." 
            class="pl-10 pr-16 py-2 border border-gray-300 rounded-lg text-sm focus:ring-indigo-500 focus:border-indigo-500 w-64"
          >
          <svg class="w-4 h-4 absolute left-3 top-1/2 transform -translate-y-1/2 text-gray-400" fill="none" stroke="currentColor" viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg"><path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M21 21l-6-6m2-5a7 7 0 11-14 0 7 7 0 0114 0z"></path></svg>
          <button 
            class="absolute right-2 top-1/2 transform -translate-y-1/2 px-2 py-1 bg-gray-100 border border-gray-300 rounded-md text-gray-600 font-medium text-xs shadow-sm"
            style="font-family: ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, 'Liberation Mono', 'Courier New', monospace;"
          >
            ⌘]
          </button>
        </div>
        
        <button 
          @click="isCreateModalOpen = true"
          class="flex items-center space-x-3 px-6 py-3 text-white font-semibold rounded-lg shadow-md transition duration-150"
          style="background-color: #5551B5; border: 1px solid #5551B5;" 
        >
          <img src="/icons/oauth-plus-icon.png" alt="Create icon" class="w-6 h-6 object-contain"/>
          <span>Create OAuth2 Client</span>
          </button>
          </div>
          </div>

    <div v-if="hasClients" class="bg-white border border-gray-200 rounded-lg shadow-sm">
        <table class="min-w-full divide-y divide-gray-200">
            <thead class="bg-gray-50">
                <tr>
                    <th class="px-6 py-3 text-left text-xs font-medium text-gray-500 uppercase tracking-wider">
                        Client Name <span class="ml-1">↓</span>
                    </th>
                    <th class="px-6 py-3 text-left text-xs font-medium text-gray-500 uppercase tracking-wider">
                        Created Date <span class="ml-1">↓</span>
                    </th>
                    <th class="px-6 py-3 text-left text-xs font-medium text-gray-500 uppercase tracking-wider">
                        Scopes <span class="ml-1">↓</span>
                    </th>
                    <th class="px-6 py-3"></th>
                </tr>
            </thead>
            <tbody class="bg-white divide-y divide-gray-200">
                <tr v-for="client in clients" :key="client.id" class="hover:bg-gray-50">
                    <td class="px-6 py-4 whitespace-nowrap text-sm font-medium text-gray-900">
                        {{ client.name }}
                    </td>
                    <td class="px-6 py-4 whitespace-nowrap text-sm text-gray-500">
                        {{ client.date }}
                    </td>
                    <td class="px-6 py-4 whitespace-nowrap text-sm">
                        <span class="px-2 inline-flex text-xs leading-5 font-semibold rounded-full bg-blue-100 text-blue-800">
                            {{ client.scopes }}
                        </span>
                    </td>
                    <td class="px-6 py-4 whitespace-nowrap text-right text-sm font-medium">
                        <button class="text-gray-400 hover:text-gray-600">
                            <svg class="w-5 h-5" fill="none" stroke="currentColor" viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg"><path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M12 5v.01M12 12v.01M12 19v.01M12 6a1 1 0 110-2 1 1 0 010 2zm0 7a1 1 0 110-2 1 1 0 010 2zm0 7a1 1 0 110-2 1 1 0 010 2z"></path></svg>
                        </button>
                    </td>
                </tr>
            </tbody>
        </table>
    </div>

    <div v-else class="flex flex-col items-center justify-center py-24 bg-white border border-gray-200 rounded-lg">
      <div class="mb-4">
        <img src="/icons/oauth-icon.png" alt="No clients icon" class="w-20 h-20 object-contain">
      </div>
      <p class="text-xl font-semibold text-gray-800 mb-2">No client have been added</p>
      <p class="text-sm text-gray-500 max-w-sm text-center">We will automatically adds you client here when you fill up the form</p>
    </div>
    
    <Transition name="fade">
      <div v-if="isCreateModalOpen" 
           class="fixed inset-0 z-[999] flex items-center justify-center bg-gray-900 bg-opacity-50"
           @click.self="closeCreateModal" 
      >
        <CreateOAuthClientModal 
          @close="closeCreateModal"
          @create-client="handleCreateClient" 
        />
      </div>
    </Transition>
    
    <Transition name="fade">
      <div v-if="isSuccessModalOpen" 
           class="fixed inset-0 z-[999] flex items-center justify-center bg-gray-900 bg-opacity-50"
           @click.self="closeSuccessModal" 
      >
        <ClientCredentialsModal 
          @close="closeSuccessModal" 
        />
      </div>
    </Transition>
  </div>
</template>

<style scoped>
/* Basic transition for fade effect */
.fade-enter-active, .fade-leave-active {
  transition: opacity 0.3s;
}
.fade-enter-from, .fade-leave-to {
  opacity: 0;
}
</style>
