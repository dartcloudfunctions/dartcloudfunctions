<template>
  <div class="container mx-auto px-4">
    <div v-if="currentStep === 'config'" class="grid grid-cols-1 gap-8">
      <!-- Title -->
      <h1 class="text-3xl font-bold">Create Functions</h1>
      <p class="text-gray-400 pt-2">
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

    <!-- Function Description Step -->
    <div v-if="currentStep === 'config'" class="p-6 flex justify-center">
      <div class="bg-white rounded-lg shadow-lg p-8 w-full max-w-3xl">
        <h2 class="text-2xl font-bold text-gray-700 mb-6">Function Description</h2>

        <!-- Function Name -->
        <div class="mb-6">
          <label for="functionName" class="block text-gray-600 font-semibold mb-2">
            Function Name <span class="text-red-500">*</span>
          </label>
          <input 
            type="text" 
            id="functionName" 
            v-model="functionName"
            @blur="saveToLocalStorage('funcName', functionName)"
            placeholder="Enter function name"
            class="w-full p-3 border border-gray-300 rounded-lg focus:outline-none focus:ring-2 focus:ring-blue-400"
          />
        </div>

        <!-- Function Description -->
        <div class="mb-6">
          <label for="functionDesc" class="block text-gray-600 font-semibold mb-2">
            Function Description <span class="text-red-500">*</span>
          </label>
          <textarea
            id="functionDesc"
            v-model="functionDesc"
            @blur="saveToLocalStorage('funcDescription', functionDesc)"
            placeholder="Describe your function..."
            rows="6"
            class="w-full p-3 border border-gray-300 rounded-lg focus:outline-none focus:ring-2 focus:ring-blue-400 resize-none"
          ></textarea>
        </div>

        <!-- Access Management -->
        <div class="mb-6">
          <label for="access" class="block text-gray-600 font-semibold mb-2">
            Access Management <span class="text-red-500">*</span>
          </label>
          <select 
            id="access" 
            v-model="access"
            @change="saveToLocalStorage('access', access)"
            class="w-full p-3 border border-gray-300 rounded-lg focus:outline-none focus:ring-2 focus:ring-blue-400 bg-gray-50"
          >
            <option value="">Select access</option>
            <option value="private">Private</option>
            <option value="public">Public</option>
          </select>
        </div>

        <!-- Navigation Buttons -->
        <div class="flex pt-6">
          <button
            @click="currentStep = 'domainDeployment'"
            :disabled="!allFieldsFilled"
            class="px-4 py-2 bg-[#42489E] text-white font-semibold rounded-lg hover:bg-cyan-700 disabled:opacity-50 disabled:cursor-not-allowed"
          >
            Continue
          </button>
        </div>
      </div>
    </div>

    <!-- Step 2: Domain Deployment -->
    <EntDomainDeployment
      v-if="currentStep === 'domainDeployment'"
      @goBack="currentStep = 'config'"
      @goToEntFuncDesc="currentStep = 'funcDesc'"
    />

    <!-- Step 3: Function Description -->
    <EntFuncDesc
      v-if="currentStep === 'funcDesc'"
      @goBack="currentStep = 'domainDeployment'"
      @goToFuncAnalyze="currentStep = 'funcAnalyze'"
    />

    <EntFuncAnalyze v-if="currentStep === 'funcAnalyze'" @goBack="currentStep = 'funcDesc'" />
  </div>
</template>

<script>
import EntDomainDeployment from './FuncStepTwo.vue'
import EntFuncDesc from './FuncStepThree.vue'
import EntFuncAnalyze from './FuncStepFour.vue'

export default {
  components: {
    EntDomainDeployment,
    EntFuncDesc,
    EntFuncAnalyze,
  },
  data() {
    return {
      currentStep: 'config',
      functionName: localStorage.getItem('funcName') || '',
      functionDesc: localStorage.getItem('funcDescription') || '',
      access: localStorage.getItem('access') || '',
      runtime: localStorage.getItem('runtime') || 'dart',
      event: localStorage.getItem('event') || 'no-event',
      integration: localStorage.getItem('integration') || 'none',
    }
  },
  computed: {
    allFieldsFilled() {
      return this.functionName.trim() && this.functionDesc.trim() && this.access
    }
  },
  methods: {
    saveToLocalStorage(key, value) {
      localStorage.setItem(key, value)
    },
    goBack() {
      if (this.currentStep === 'config') {
        console.log('Already at the first step')
      } else if (this.currentStep === 'domainDeployment') {
        this.currentStep = 'config'
      } else if (this.currentStep === 'funcDesc') {
        this.currentStep = 'domainDeployment'
      }
    },
    saveSelections() {
      localStorage.setItem('runtime', this.runtime)
      localStorage.setItem('event', this.event)
      localStorage.setItem('integration', this.integration)
    }
  },
}
</script>

<style scoped>
pre {
  font-family: monospace;
  white-space: pre-wrap;
  border: 1px solid #ddd;
}

select {
  outline: none !important;
  border: 1px solid #ccc !important;
  box-shadow: none !important;
}
</style>
