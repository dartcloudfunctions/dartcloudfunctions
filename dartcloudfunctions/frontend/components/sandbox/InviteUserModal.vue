<template>
<div class="bg-white rounded-xl shadow-2xl w-full max-w-md mx-4 transform transition-all">
    
    <div class="flex items-center justify-between p-6 border-b">
      <div class="flex items-center space-x-3">
        <svg class="w-6 h-6 text-indigo-600" fill="currentColor" viewBox="0 0 20 20" xmlns="http://www.w3.org/2000/svg"><path d="M13 6a3 3 0 11-6 0 3 3 0 016 0zM18 8a2 2 0 11-4 0 2 2 0 014 0zM14 15a4 4 0 00-8 0v1h8v-1zM3 8a2 2 0 11-4 0 2 2 0 014 0zM7 14a6 6 0 00-6 6v1h12v-1a6 6 0 00-6-6zM3 13a4 4 0 014-4h6a4 4 0 014 4v6a4 4 0 01-4 4H7a4 4 0 01-4-4v-6zM4 7a3 3 0 013-3h6a3 3 0 013 3v6a3 3 0 01-3 3H7a3 3 0 01-3-3V7z"></path></svg>
        <h3 class="text-xl font-semibold text-gray-900">Invite people to your Dashboard</h3>
      </div>
      <button @click="$emit('close')" class="text-gray-400 hover:text-gray-600">
        <svg class="w-6 h-6" fill="none" stroke="currentColor" viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg"><path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M6 18L18 6M6 6l12 12"></path></svg>
      </button>
    </div>

    <div class="px-6 pt-4 pb-8">
      <p class="text-sm text-gray-500 mb-6">we'll email them instructions and a link to create an account.</p>

      <div class="space-y-6">
        
        <div>
          <label for="invite-email" class="block text-sm font-medium text-gray-700 mb-1 flex items-center">
            Invite email
          </label>
          <div class="relative">
            <svg class="w-4 h-4 absolute left-3 top-1/2 transform -translate-y-1/2 text-gray-400" fill="none" stroke="currentColor" viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg"><path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M21 21l-6-6m2-5a7 7 0 11-14 0 7 7 0 0114 0z"></path></svg>

            <input
              type="email"
              id="invite-email"
              placeholder="Email address"
              v-model="email"
              class="w-full pl-10 pr-10 py-2 border border-gray-300 rounded-lg text-sm bg-white focus:ring-indigo-500 focus:border-indigo-500" 
            >
            <button v-if="email" @click="email = ''" class="absolute right-2 top-1/2 transform -translate-y-1/2 px-1 text-gray-400 hover:text-gray-600">
              <svg class="w-4 h-4" fill="none" stroke="currentColor" viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg"><path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M6 18L18 6M6 6l12 12"></path></svg>
            </button>
          </div>
        </div>

        <!-- <div>
          <label for="select-team" class="block text-sm font-medium text-gray-700 mb-1 flex items-center">
            Select team
            <svg class="w-4 h-4 ml-1 text-gray-400" fill="none" stroke="currentColor" viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg"><path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M13 16h-1v-4h-1m1-4h.01M21 12a9 9 0 11-18 0 9 9 0 0118 0z"></path></svg>
          </label>
          <select
            id="select-team"
            v-model="selectedTeam"
            @change="handleTeamChange"
            class="w-full pl-3 pr-10 py-2 border border-gray-300 rounded-lg text-sm bg-white focus:ring-indigo-500 focus:border-indigo-500"
          >
            <option value="">Select a team</option>
            <option value="Team 1">Team 1</option>
            <option value="Team 2">Team 2</option>
            <option value="Team 3">Team 3</option>
          </select>
        </div> -->

        <TeamCreationBox 
          v-if="teamBoxState !== 'state_1'"
          :state="teamBoxState" 
          :selectedTeamName="selectedTeam"
          @transitionTo="transitionTo"
        />
        
        <div>
          <label for="select-role" class="block text-sm font-medium text-gray-700 mb-1 flex items-center">
            Select Role
            <svg class="w-4 h-4 ml-1 text-gray-400" fill="none" stroke="currentColor" viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg"><path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M13 16h-1v-4h-1m1-4h.01M21 12a9 9 0 11-18 0 9 9 0 0118 0z"></path></svg>
          </label>
          <select
            id="select-role"
            v-model="selectedRole"
            class="w-full pl-3 pr-10 py-2 border border-gray-300 rounded-lg text-sm bg-white focus:ring-indigo-500 focus:border-indigo-500"
          >
            <option value="Admin">Admin</option>
            <option value="Editor">Editor</option>
            <option value="View">View</option>
          </select>
           </div>
      </div>
    </div>

    <div class="flex justify-center space-x-3 p-4 bg-gray-50 border-t rounded-b-xl">
      <button
        @click="$emit('close')"
        class="px-4 py-2 text-sm font-semibold text-gray-700 bg-white border border-gray-300 rounded-lg shadow-sm hover:bg-gray-50 transition"
      >
        Cancel
      </button>
      <button
        @click="inviteUser"
        :disabled="!isFormValid"
        class="px-4 py-2 text-sm font-semibold text-white rounded-lg shadow-md transition duration-150"
        :class="isFormValid ? 'bg-indigo-700 hover:bg-indigo-800' : 'bg-indigo-400 cursor-not-allowed'"
      >
        Invite
      </button>
    </div>
</div>
</template>

<script setup>
import { ref, computed, defineEmits, defineAsyncComponent } from 'vue';

const TeamCreationBox = defineAsyncComponent(() => import('./TeamCreationBox.vue'));

const emit = defineEmits(['close', 'userInvited']); 

const email = ref(''); 
const selectedTeam = ref(''); 
const selectedRole = ref('Admin'); 

// States: 'state_1' (Hidden/Initial), 'state_2' (Detailed/Dropdown), 'state_3' (Simple/Button Only)
const teamBoxState = ref('state_1'); 

// Handler for when the team selection changes
const handleTeamChange = () => {
    // FIX: When a team is selected, start the flow at the detailed box (Image 2)
    if (selectedTeam.value && selectedTeam.value !== '') {
        teamBoxState.value = 'state_2'; 
    } else {
        // If selection is cleared or empty, hide the box (Image 1/4 state)
        teamBoxState.value = 'state_1'; 
    }
};

// Event handler from the TeamCreationBox to transition the state
const transitionTo = (newState) => {
    // The nested box sends the next state directly (state_3 or state_1)
    teamBoxState.value = newState;
};

const isFormValid = computed(() => {
  return email.value.trim() !== '' && selectedTeam.value !== '';
});

// FINAL INVITATION ACTION 
const inviteUser = () => {
  if (isFormValid.value) {
    const userData = {
        email: email.value,
        name: email.value.split('@')[0], 
        team: selectedTeam.value,
        role: selectedRole.value,
        dateAdded: new Date().toLocaleDateString('en-US', { month: 'short', day: 'numeric', year: 'numeric' }),
        img: `https://i.pravatar.cc/50?u=${email.value}`, 
    };
    
    emit('userInvited', userData);
    emit('close'); 
  }
};
</script>