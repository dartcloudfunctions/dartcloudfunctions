<template>
  <div class="mt-4 p-4 border border-gray-200 rounded-lg bg-gray-50">
    
    <template v-if="state === 'state_2'">
      <p class="text-sm font-semibold text-gray-900 mb-2 text-center">No team yet</p>
      <div class="flex items-center space-x-3 justify-center">
        <label for="inner-team-name-label" class="text-sm font-medium text-gray-700">Team Name</label>
        <div class="flex-grow max-w-[120px]">
          <select
            id="inner-team-name-label"
            :value="selectedTeamName"
            class="w-full pl-3 pr-10 py-2 border border-gray-300 rounded-lg text-sm bg-white focus:ring-indigo-500 focus:border-indigo-500"
          >
            <option :value="selectedTeamName">{{ selectedTeamName }}</option>
          </select>
        </div>
        <button
          @click="$emit('transitionTo', 'state_3')" 
          class="flex-shrink-0 px-4 py-2 text-sm font-semibold text-white bg-indigo-700 rounded-lg shadow-md hover:bg-indigo-800 transition duration-150"
        >
          Create team
        </button>
      </div>
    </template>

    <template v-else-if="state === 'state_3'">
      <p class="text-sm font-semibold text-gray-900 mb-4 text-center">No team yet</p>
      <div class="flex justify-center">
        <button
          @click="$emit('transitionTo', 'state_1')" 
          class="px-6 py-2 text-sm font-semibold text-white bg-indigo-700 rounded-lg shadow-md hover:bg-indigo-800 transition duration-150"
        >
          Create team
        </button>
      </div>
    </template>
  </div>
</template>

<script setup>
import { defineProps, defineEmits } from 'vue';

defineProps({
  state: {
    type: String,
    required: true,
  },
  selectedTeamName: {
    type: String,
    required: true,
  },
});

const emit = defineEmits(['transitionTo']);
</script>