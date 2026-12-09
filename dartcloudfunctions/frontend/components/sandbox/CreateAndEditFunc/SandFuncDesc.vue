<template>
  <div>
    <!-- Header -->
    <div class="grid grid-cols-1 gap-8">
      <h1 class="text-3xl font-bold">Create Functions</h1>
      <p class="text-gray-400">
        Here you can manage and review your deployed and draft functions.
      </p>

      <!-- Steps -->
      <div class="flex space-x-4 pt-6">
        <div class="bg-blue-100 border border-blue-400 rounded-lg px-6 py-3 font-semibold">
          Function Description
        </div>
        <div class="border border-gray-300 rounded-lg px-6 py-3 text-gray-500">
          Create Function
        </div>
        <div class="border border-gray-300 rounded-lg px-6 py-3 text-gray-500">
          Function Configuration
        </div>
      </div>
    </div>

    <!-- ENT Style Card -->
    <div class="p-6 flex justify-center mt-8">
      <div class="bg-white rounded-xl shadow-lg p-8 w-full max-w-3xl">

        <h2 class="text-2xl font-bold text-gray-700 mb-6">
          Function Description
        </h2>

        <!-- Function Name -->
        <div class="mb-6">
          <label class="block text-gray-600 font-semibold mb-2">
            Function Name <span class="text-red-500">*</span>
          </label>
          <input v-model="functionName" type="text" placeholder="Enter function name"
            class="w-full p-3 border border-gray-300 rounded-lg focus:outline-none focus:ring-2 focus:ring-blue-400" />
        </div>

        <!-- Description -->
        <div class="mb-6">
          <label class="block text-gray-600 font-semibold mb-2">
            Function Description <span class="text-red-500">*</span>
          </label>
          <textarea v-model="functionDescription" rows="6" placeholder="Describe your function..."
            class="w-full p-3 border border-gray-300 rounded-lg focus:outline-none focus:ring-2 focus:ring-blue-400 resize-none"></textarea>
        </div>

        <!-- Trigger Type -->
        <div class="mb-6">
          <label class="block text-gray-600 font-semibold mb-2">
            Trigger Type <span class="text-red-500">*</span>
          </label>
          <select v-model="triggerType"
            class="w-full p-3 border border-gray-300 rounded-lg focus:outline-none focus:ring-2 focus:ring-blue-400 bg-gray-50">
            <option value="">Select trigger type</option>
            <option v-for="trigger in triggerTypes" :key="trigger.id" :value="trigger.id">
              {{ trigger.type }} - {{ trigger.description }}
            </option>
          </select>
        </div>

        <!-- Navigation -->
        <div class="flex pt-6">
          <button
            @click="$emit('next')"
            :disabled="!allFieldsFilled"
            class="px-6 py-3 bg-[#42489E] text-white font-semibold rounded-lg hover:bg-cyan-700 disabled:opacity-50"
          >
            Continue
          </button>
        </div>

      </div>
    </div>
  </div>
</template>

<script>
export default {
  data() {
    return {
      functionName: '',
      functionDescription: '',
      triggerType: 'public',
      triggerTypes: [
        { id: 'public', type: 'Public', description: 'Function is accessible to the public internet' },
        { id: 'private', type: 'Private', description: 'Function requires authentication' }
      ]
    }
  },
  computed: {
    allFieldsFilled() {
      return (
        this.functionName.trim() &&
        this.functionDescription.trim() &&
        this.triggerType
      )
    }
  }
}
</script>