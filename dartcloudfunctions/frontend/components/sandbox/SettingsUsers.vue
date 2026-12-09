<template>
  <div class="space-y-8 p-6 bg-white rounded-xl">
    
    <div class="border-b pb-4">
      <h2 class="text-2xl font-semibold text-gray-900">Users & Roles</h2>
    </div>

    <section class="space-y-4">
      <div v-if="staticUsers.length > 0" class="flex items-center py-2 border-b border-gray-100">
        <div class="flex items-center space-x-4 w-[35%]"> 
          <img 
            src="https://i.pravatar.cc/50?img=1" 
            alt="Barney Kim" 
            class="w-10 h-10 rounded-full object-cover"
          >
          <div class="text-sm">
            <p class="font-medium text-gray-900">Barney Kim</p>
            <p class="text-gray-500">james@alignrui.com</p>
          </div>
        </div>
        <div class="flex justify-between items-center w-[65%] text-sm pr-4"> 
          <p class="text-gray-900 w-2/12 pl-14">CTO</p> 
          <p class="text-indigo-600 font-medium w-2/12 pl-12">Admin</p> 
          <p class="text-gray-500 w-3/12 pl-8 text-left">May 6, 2024</p>
          <div class="w-1/12"></div>
        </div>
      </div>
    </section>

    <section class="space-y-4">
      <div class="flex justify-between items-center">
        <div class="space-y-1">
          <h3 class="text-xl font-semibold text-gray-900">Users List ({{ allUsers.length }})</h3>
          <p class="text-sm text-gray-500">View all your clients information.</p>
        </div>
        
        <div class="flex space-x-3 items-center">
          <div class="relative">
            <input 
              type="text" 
              placeholder="Search clients..." 
              class="pl-10 pr-12 py-2 border border-gray-300 rounded-lg text-sm focus:ring-indigo-500 focus:border-indigo-500 w-64"
            >
            <svg class="w-4 h-4 absolute left-3 top-1/2 transform -translate-y-1/2 text-gray-400" fill="none" stroke="currentColor" viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg"><path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M21 21l-6-6m2-5a7 7 0 11-14 0 7 7 0 0114 0z"></path></svg>
            <button 
              class="absolute right-2 top-1/2 transform -translate-y-1/2 px-2 py-1 bg-gray-100 border border-gray-300 rounded-md text-gray-600 font-medium text-xs shadow-sm hover:bg-gray-200"
            >
              #1
            </button>
          </div>
          
          <button
            @click="isInviteModalOpen = true"
            class="flex items-center space-x-2 px-4 py-2 bg-indigo-600 text-white font-semibold rounded-lg shadow-md hover:bg-indigo-700 transition duration-150"
          >
            <img src="/icons/oauth-plus-icon.png" alt="Add icon" class="w-5 h-5">
            <span>Add new user</span>
          </button>
        </div>
      </div>

      <div class="bg-white border border-gray-200 rounded-lg">
        <table class="min-w-full">
            <thead class="bg-white border-b border-gray-200"> 
                <tr>
                    <th class="pl-4 pr-1 py-3 w-12 text-left">
                        <input type="checkbox" class="h-4 w-4 text-indigo-600 border-gray-300 rounded">
                    </th> 
                    <th class="pl-3 pr-6 py-3 w-4/12 text-left text-xs font-medium text-gray-500 uppercase tracking-wider">
                        Name <span class="ml-1">↓</span>
                    </th>
                    <th class="pl-6 pr-4 py-3 w-2/12 text-left text-xs font-medium text-gray-500 uppercase tracking-wider">
                        Team <span class="ml-1">↓</span>
                    </th>
                    <th class="pl-4 pr-4 py-3 w-2/12 text-left text-xs font-medium text-gray-500 uppercase tracking-wider">
                        Role <span class="ml-1">↓</span>
                    </th>
                    <th class="pl-4 pr-6 py-3 w-2/12 text-left text-xs font-medium text-gray-500 uppercase tracking-wider whitespace-nowrap">
                        Date Added <span class="ml-0.5">↓</span>
                    </th>
                    <th class="pr-4 pl-0 py-3 w-1/12"></th>
                </tr>
            </thead>
            <tbody class="bg-white divide-y divide-gray-200">
                
                <tr v-for="user in allUsers" :key="user.email" class="hover:bg-gray-50">
                    <td class="pl-4 pr-1 py-4 whitespace-nowrap">
                        <input type="checkbox" class="h-4 w-4 text-indigo-600 border-gray-300 rounded">
                    </td>
                    <td class="pl-3 pr-6 py-4 whitespace-nowrap">
                        <div class="flex items-center space-x-3">
                            <img :src="user.img" :alt="user.name" class="w-8 h-8 rounded-full">
                            <div class="text-sm">
                                <p class="font-medium text-gray-900">{{ user.name }}</p>
                                <p class="text-gray-500">{{ user.email }}</p>
                            </div>
                        </div>
                    </td>
                    <td class="pl-6 pr-4 py-4 whitespace-nowrap text-sm text-gray-900">
                         {{ user.team }}
                    </td>
                    <td class="pl-4 pr-4 py-4 whitespace-nowrap text-sm" :class="{'text-indigo-600 font-medium': user.role === 'Admin'}">
                         {{ user.role }}
                    </td>
                    <td class="pl-4 pr-6 py-4 whitespace-nowrap text-sm text-gray-500">
                        {{ user.dateAdded }}
                    </td>
                    <td class="pr-4 pl-0 py-4 whitespace-nowrap text-center">
                        <button class="text-gray-400 hover:text-gray-600">
                            <svg class="w-5 h-5" fill="none" stroke="currentColor" viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg"><path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M5 12h.01M12 12h.01M19 12h.01M6 12a1 1 0 11-2 0 1 1 0 012 0zm7 0a1 1 0 11-2 0 1 1 0 012 0zm7 0a1 1 0 11-2 0 1 1 0 012 0z"></path></svg>
                        </button>
                    </td>
                </tr>

            </tbody>
        </table>
      </div>
    </section>
  </div>
    
  <Transition name="fade">
    <div v-if="isInviteModalOpen"
      class="fixed inset-0 z-[999] flex items-center justify-center bg-gray-900 bg-opacity-50"
      @click.self="isInviteModalOpen = false"
    >
      <InviteUserModal
        @close="isInviteModalOpen = false"
        @userInvited="addNewUserToDashboard"
      />
    </div>
  </Transition>
</template>

<script setup>
import { ref, defineAsyncComponent, computed } from 'vue';

const InviteUserModal = defineAsyncComponent(() => import('./InviteUserModal.vue'));

const isInviteModalOpen = ref(false);

// Static user data (from your initial table rows)
const staticUsers = ref([
    { name: 'Barney Kim', email: 'james@alignrui.com', team: 'CTO', role: 'Admin', dateAdded: 'May 6, 2024', img: 'https://i.pravatar.cc/50?img=1' },
    { name: 'Pecky Andrew', email: 'pecky@alignrui.com', team: 'QA', role: 'View', dateAdded: 'May 6, 2024', img: 'https://i.pravatar.cc/50?img=35' },
    { name: 'James Brown', email: 'james.brown@alignrui.com', team: 'Dev', role: 'Editor', dateAdded: 'May 6, 2024', img: 'https://i.pravatar.cc/50?img=50' },
    { name: 'Jenny Kelly', email: 'jenny@alignrui.com', team: 'Dev', role: 'View', dateAdded: 'May 6, 2024', img: 'https://i.pravatar.cc/50?img=26' },
]);

// Reactive array to store new invited users
const invitedUsers = ref([]);

// Combines static users and newly invited users
const allUsers = computed(() => {
    // Return all users, prioritizing the newest ones (invitedUsers) if you want them on top.
    return [...invitedUsers.value, ...staticUsers.value];
});


// Function called by the modal when a user is invited
const addNewUserToDashboard = (newUser) => {
    // Add the new user to the local array
    invitedUsers.value.unshift(newUser);
    // Close the modal
    isInviteModalOpen.value = false;
};
</script>

<style>
/* Transition styles for the modal overlay */
.fade-enter-active,
.fade-leave-active {
  transition: opacity 0.3s ease;
}
.fade-enter-from,
.fade-leave-to {
  opacity: 0;
}
</style>