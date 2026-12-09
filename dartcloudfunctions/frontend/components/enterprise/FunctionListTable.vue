<template>
    <FuncStepFour @functionCreated="addNewFunction" />

    <div class="mt-6 bg-white p-4 rounded-sm shadow-sm border border-gray-200">
        <!-- Header -->
        <div class="flex flex-col sm:flex-row sm:justify-between sm:items-center mb-6">
            <div class="mb-4 sm:mb-0">
                <h1 class="text-xl font-semibold">Function List</h1>
                <p class="text-sm text-gray-500">
                    View and manage all available functions.
                </p>
            </div>

            <!-- Search / Filter / Sort -->
            <div class="flex items-center gap-2 flex-wrap">
                <div class="relative flex items-center border border-gray-300 rounded-md overflow-hidden">
                    <span class="absolute left-3 text-gray-500">🔍</span>
                    <input type="text" v-model="searchQuery" placeholder="Search..."
                        class="pl-10 pr-2 py-2 text-sm w-40 sm:w-64 focus:outline-none focus:ring-1 focus:ring-blue-500" />
                    <button
                        class="px-3 py-2 text-sm font-medium bg-gray-100 border-l border-gray-300 hover:bg-gray-200 transition-colors">
                        #1
                    </button>
                </div>

                <button
                    class="flex items-center px-3 py-2 text-black bg-white rounded-md border border-gray-300 gap-1 text-sm hover:bg-gray-50 transition-colors">
                    <svg class="w-4 h-4" fill="none" stroke="currentColor" viewBox="0 0 24 24"
                        xmlns="http://www.w3.org/2000/svg">
                        <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2"
                            d="M3 4a1 1 0 011-1h16a1 1 0 011 1v2.586a1 1 0 01-.293.707l-6.414 6.414a1 1 0 00-.293.707v7l-4 2v-8.414a1 1 0 00-.293-.707L3.293 7.293A1 1 0 013 6.586V4z">
                        </path>
                    </svg>
                    <span>Filter</span>
                </button>

                <button
                    class="flex items-center px-3 py-2 text-black bg-white rounded-md border border-gray-300 gap-1 text-sm hover:bg-gray-50 transition-colors">
                    <span>Sort by</span>
                    <svg class="w-4 h-4" fill="none" stroke="currentColor" viewBox="0 0 24 24"
                        xmlns="http://www.w3.org/2000/svg">
                        <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M19 9l-7 7-7-7"></path>
                    </svg>
                </button>
            </div>
        </div>

        <!-- Table Header -->
        <div
            class="grid grid-cols-[3fr_3fr_3fr_3fr_1fr] gap-6 text-sm font-semibold text-gray-800 p-4 rounded-t-lg bg-[#FAFAFA] border-b border-gray-200">
            <div>Function Name</div>
            <div class="flex items-center gap-1">
                Last Changed By
                <svg class="w-4 h-4 text-gray-400" fill="none" stroke="currentColor" viewBox="0 0 24 24"
                    xmlns="http://www.w3.org/2000/svg">
                    <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2"
                        d="M13 16h-1v-4h-1m1-4h.01M21 12a9 9 0 11-18 0 9 9 0 0118 0z"></path>
                </svg>
            </div>
            <div>Created At</div>
            <div>Event</div>
            <div class="text-center">Actions</div>
        </div>

        <!-- Function Rows -->
        <div v-for="func in filteredFunctions" :key="func.id"
            class="grid grid-cols-[3fr_3fr_3fr_3fr_1fr] gap-6 p-4 border-b border-gray-100 hover:bg-gray-50 transition-colors">
            <div class="text-black font-medium whitespace-nowrap overflow-hidden text-ellipsis">{{ func.name }}</div>

            <div class="flex items-center gap-2 text-sm">
                <img :src="func.lastChangedBy.avatar" :alt="func.lastChangedBy.name"
                    class="w-8 h-8 rounded-full object-cover border border-gray-200 flex-shrink-0" />
                <span class="text-gray-900 font-medium whitespace-nowrap overflow-hidden text-ellipsis">{{
                    func.lastChangedBy.name }}</span>
            </div>

            <div class="text-sm text-gray-700 whitespace-nowrap">{{ func.createdAt }}</div>

            <div class="text-sm text-gray-700 whitespace-nowrap">{{ func.event }}</div>

            <div class="flex justify-center relative">
                <button @click="handleToggleDropdown(func.id)"
                    class="p-1 rounded-full hover:bg-gray-200 transition-colors">
                    <svg class="w-5 h-5 text-gray-600" fill="currentColor" viewBox="0 0 24 24"
                        xmlns="http://www.w3.org/2000/svg">
                        <path
                            d="M12 8c1.1 0 2-.9 2-2s-.9-2-2-2-2 .9-2 2 .9 2 2 2zm0 2c-1.1 0-2 .9-2 2s.9 2 2 2 2-.9 2-2-.9-2-2-2zm0 6c-1.1 0-2 .9-2 2s.9 2 2 2 2-.9 2-2-.9-2-2-2z">
                        </path>
                    </svg>
                </button>

                <!-- Dropdown -->
                <div v-if="activeDropdownId === func.id"
                    class="absolute right-0 top-full mt-2 bg-white rounded-md shadow-lg w-40 z-10 border border-gray-200">
                    <ul class="text-sm text-gray-700 py-1">
                        <li v-for="(option, index) in menuOptions" :key="index">
                            <button @click="selectAction(option.action, func.id)"
                                class="w-full text-left px-4 py-2 hover:bg-gray-100 transition-colors">
                                {{ option.label }}
                            </button>
                            <div v-if="index !== menuOptions.length - 1"
                                class="mx-auto my-1 w-4/5 border-t border-gray-200"></div>
                        </li>
                    </ul>
                </div>
            </div>
        </div>

        <!-- Empty State -->
        <div v-if="!filteredFunctions.length" class="text-center p-8 text-gray-500">
            No functions found matching your criteria.
        </div>
    </div>
</template>

<script setup>
import { ref, computed, onMounted } from 'vue';
import axios from 'axios';
import { useApiV1BaseUrl } from '~/composables/useApiBaseUrl';

// Props
defineProps({
    pageSize: Number
});

// Local state
const functions = ref([]);
const searchQuery = ref('');
const activeDropdownId = ref(null);

// Dropdown menu options
const menuOptions = [
    { label: 'View Details', action: 'view' },
    { label: 'Edit Function', action: 'edit' },
    { label: 'Delete Function', action: 'delete' },
];

// API base & Project ID
const API_BASE = `${useApiV1BaseUrl()}/functions`;
const PROJECT_ID = 'sjvPPEtR3yZWBbmXAxt4ov4o';

// --- Methods ---
const handleToggleDropdown = (id) => {
    activeDropdownId.value = activeDropdownId.value === id ? null : id;
};

const deleteFunction = async (funcId) => {
    if (!globalThis.confirm('Are you sure you want to delete this function?')) {
        return;
    }

    try {
        const idToken = localStorage.getItem('idToken');
        if (!idToken) throw new Error('No auth token found.');

        await axios.delete(`${API_BASE}/${funcId}`, {
            headers: {
                'Authorization': `Bearer ${idToken}`
            }
        });

        functions.value = functions.value.filter(func => func.id !== funcId);
        globalThis.alert('Function deleted successfully.');
    } catch (err) {
        const message = err?.response?.data?.error?.message || 'Failed to delete function.';
        console.error('Error deleting function:', err);
        globalThis.alert(message);
    }
};

const selectAction = async (action, funcId) => {
    activeDropdownId.value = null;

    if (action === 'delete') {
        await deleteFunction(funcId);
        return;
    }

    console.log('Action selected:', action, 'for function ID:', funcId);
};

// --- Computed ---
const filteredFunctions = computed(() => {
    if (!searchQuery.value) return functions.value;
    return functions.value.filter(func =>
        func.name.toLowerCase().includes(searchQuery.value.toLowerCase())
    );
});

// --- Fetch functions from API using Axios ---
const fetchFunctions = async () => {
    try {
        const idToken = localStorage.getItem('idToken');
        if (!idToken) throw new Error('No auth token found.');

        const response = await axios.get(`${API_BASE}/${PROJECT_ID}`, {
            headers: {
                'Authorization': `Bearer ${idToken}`
            }
        });

        const data = response.data;
        if (data.status === 'success') {
            functions.value = data.data.map(func => ({
                id: func.id,
                name: func.name,
                lastChangedBy: {
                    name: func.last_change_by || 'Unknown',
                    avatar: `https://ui-avatars.com/api/?name=${func.last_change_by || "Unknown"}&background=random`
                },
                createdAt: new Date(func.created_at).toLocaleString(),
                event: func.status || "draft"
            }));
        } else {
            console.error('Failed to fetch functions', data);
        }
    } catch (err) {
        console.error('Error fetching functions:', err);
    }
};

// --- Add new deployed function to table ---
const addNewFunction = (newFunc) => {
    // newFunc is emitted from FuncStepFour.vue
    functions.value.unshift(newFunc); // Top pe add karo
};

// Fetch on component mount
onMounted(fetchFunctions);
</script>


<style scoped>
/* Tailwind handles most styling */
</style>
