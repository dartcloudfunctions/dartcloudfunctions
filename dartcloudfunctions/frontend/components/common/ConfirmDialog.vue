<template>
  <Transition name="fade">
    <div v-if="open" class="fixed inset-0 z-[1000] flex items-center justify-center bg-black/40">
      
      <div class="bg-white rounded-xl w-[420px] p-6 shadow-xl">
        
        <h3 class="text-lg font-semibold text-gray-900">
          {{ title }}
        </h3>

        <p class="text-sm text-gray-500 mt-2">
          {{ message }}
        </p>

        <div class="flex justify-end space-x-3 mt-6">
          
          <button
            @click="$emit('cancel')"
            class="px-4 py-2 text-sm rounded-lg border border-gray-300 hover:bg-gray-100"
          >
            Cancel
          </button>

          <button
            @click="$emit('confirm')"
            :class="[
              'px-4 py-2 text-sm rounded-lg text-white',
              variant === 'danger'
                ? 'bg-red-600 hover:bg-red-700'
                : 'bg-indigo-600 hover:bg-indigo-700'
            ]"
          >
            {{ confirmText }}
          </button>

        </div>
      </div>

    </div>
  </Transition>
</template>

<script setup>
defineProps({
  open: Boolean,
  title: String,
  message: String,
  confirmText: String,
  variant: String
})
</script>