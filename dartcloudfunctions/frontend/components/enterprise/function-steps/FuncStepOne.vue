<template>
  <div class="container mx-auto px-4">
    <div v-if="currentStep === 'config'" class="grid grid-cols-1 gap-8">
      <!-- Title -->
      <h1 class="text-3xl font-bold">
        {{ isEditMode ? 'Edit Function Details' : 'Create Function' }}
      </h1>
      <p class="text-gray-400 pt-2">
        Start with the metadata that identifies this function in the project.
      </p>

      <!-- Steps -->
      <div class="flex flex-wrap gap-3 pt-6">
        <div class="bg-blue-100 border border-blue-400 rounded-lg px-6 py-3 font-semibold">
          Details
        </div>
        <div class="border border-gray-300 rounded-lg px-6 py-3 text-gray-500">
          Code
        </div>
        <div class="border border-gray-300 rounded-lg px-6 py-3 text-gray-500">
          Dockerfile
        </div>
        <div class="border border-gray-300 rounded-lg px-6 py-3 text-gray-500">
          pubspec.yaml
        </div>
        <div class="border border-gray-300 rounded-lg px-6 py-3 text-gray-500">
          Review & Deploy
        </div>
      </div>
    </div>

    <!-- Function Description Step -->
    <div v-if="currentStep === 'config'" class="py-10 flex justify-center">
      <div class="bg-white rounded-lg shadow-lg p-8 w-full max-w-3xl">
        <h2 class="text-2xl font-bold text-gray-700 mb-6">Function Details</h2>

        <!-- Function Name -->
        <div class="mb-6">
          <label for="functionName" class="block text-gray-600 font-semibold mb-2">
            Function Name <span class="text-red-500">*</span>
          </label>
          <input type="text" id="functionName" v-model="functionName"
            @blur="syncDetails" placeholder="Enter function name"
            class="w-full p-3 border border-gray-300 rounded-lg focus:outline-none focus:ring-2 focus:ring-blue-400" />
        </div>

        <!-- Function Description -->
        <div class="mb-6">
          <label for="functionDesc" class="block text-gray-600 font-semibold mb-2">
            Function Description <span class="text-red-500">*</span>
          </label>
          <textarea id="functionDesc" v-model="functionDesc" @blur="syncDetails"
            placeholder="Describe your function..." rows="6"
            class="w-full p-3 border border-gray-300 rounded-lg focus:outline-none focus:ring-2 focus:ring-blue-400 resize-none"></textarea>
        </div>

        <!-- Access Management -->
        <!-- <div class="mb-6">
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
        </div> -->

        <!-- Trigger Type -->
        <div class="mb-6">
          <label for="triggerType" class="block text-gray-600 font-semibold mb-2">
            Trigger Type <span class="text-red-500">*</span>
          </label>
          <select id="triggerType" v-model="triggerType" @change="syncDetails"
            @touchstart="handleTouchStart"
            class="w-full p-3 border border-gray-300 rounded-lg focus:outline-none focus:ring-2 focus:ring-blue-400 bg-gray-50 appearance-none cursor-pointer"
            :disabled="isLoadingTriggerTypes"
            style="-webkit-appearance: menulist; -moz-appearance: menulist; appearance: menulist;">
            <option value="">Select trigger type</option>
            <option v-for="trigger in triggerTypes" :key="trigger.id" :value="trigger.id">
              {{ trigger.type }} - {{ trigger.description }}
            </option>
          </select>
          <p v-if="triggerTypeError" class="text-sm text-amber-600 mt-2">
            {{ triggerTypeError }}
          </p>
          <p v-if="isLoadingTriggerTypes" class="text-sm text-gray-500 mt-2">
            Loading trigger types...
          </p>
        </div>

        <p v-if="formError" class="text-sm text-red-600 mb-4">
          {{ formError }}
        </p>

        <!-- Navigation Buttons -->
        <div class="flex justify-between gap-3 pt-6">
          <button @click="$emit('back')"
            class="px-4 py-2 bg-gray-200 text-gray-600 font-semibold rounded-lg hover:bg-gray-300">
            Back
          </button>
          <button @click="goToCodeStep"
            class="px-4 py-2 bg-[#42489E] text-white font-semibold rounded-lg hover:bg-cyan-700 disabled:opacity-50 disabled:cursor-not-allowed">
            Continue
          </button>
        </div>
      </div>
    </div>

    <!-- Step 2: Domain Deployment -->
    <EntDomainDeployment v-if="currentStep === 'domainDeployment'" @goBack="currentStep = 'config'"
      @goToEntFuncDesc="currentStep = 'funcDesc'" />

    <!-- Step 3: Function Description -->
    <EntFuncDesc v-if="currentStep === 'funcDesc'" @goBack="currentStep = 'domainDeployment'"
      @goToFuncAnalyze="currentStep = 'yamlUpload'" />

    <!-- Step 4: YAML Upload -->
    <EntYamlUpload v-if="currentStep === 'yamlUpload'" @goBack="currentStep = 'funcDesc'"
      @goToDeploy="currentStep = 'funcAnalyze'" />

    <!-- Step 5: Deploy -->
    <EntFuncAnalyze v-if="currentStep === 'funcAnalyze'" @goBack="currentStep = 'yamlUpload'"
      @goBackToFunctions="$emit('goBackToFunctions')" />
  </div>
</template>

<script>
import EntDomainDeployment from './FuncStepTwo.vue'
import EntFuncDesc from './FuncStepThree.vue'
import EntYamlUpload from './FuncStepFour.vue'
import EntFuncAnalyze from './FuncStepFive.vue'
import { useApiV1BaseUrl } from '~/composables/useApiBaseUrl'
import { useFunctionBuilder } from '~/composables/useFunctionBuilder'
import { normalizeFunctionAccessMode } from '~/utils/functionDeployment'

const builder = useFunctionBuilder()

export default {
  emits: ['back', 'goBackToFunctions'],
  components: {
    EntDomainDeployment,
    EntFuncDesc,
    EntYamlUpload,
    EntFuncAnalyze,
  },
  data() {
    return {
      currentStep: 'config',
      isEditMode: localStorage.getItem("edit_mode") === "true",
      editFunction: JSON.parse(localStorage.getItem("edit_function") || "null"),
      functionName: globalThis.localStorage?.getItem('funcName') || '',
      functionDesc: globalThis.localStorage?.getItem('funcDescription') || '',
      access: globalThis.localStorage?.getItem('access') || '',
      triggerType: globalThis.localStorage?.getItem('triggerType') || 'public', // Default to 'public'
      triggerTypes: [
        { id: 'public', type: 'Public', description: 'Function is accessible to the public internet' },
        { id: 'private', type: 'Private', description: 'Function requires authentication' }
      ], // Fallback static list
      isLoadingTriggerTypes: false,
      triggerTypeError: null,
      formError: '',
      runtime: globalThis.localStorage?.getItem('runtime') || 'dart',
      event: globalThis.localStorage?.getItem('event') || 'no-event',
      integration: globalThis.localStorage?.getItem('integration') || 'none',
    }
  },
  computed: {
    allFieldsFilled() {
      // Access Management field is commented out, so only check: name, description, and triggerType
      return this.functionName.trim() && this.functionDesc.trim() && this.triggerType
    }
  },
  mounted() {
    this.fetchTriggerTypes()

    if (this.isEditMode && this.editFunction) {
      this.functionName = this.editFunction.name || ''
      this.functionDesc = this.editFunction.description || ''
      this.access = this.editFunction.access_management || 'private'
      this.triggerType = this.editFunction.trigger_type || this.triggerType || 'public'
    }
    this.syncDetails()
  },
  methods: {
    handleTouchStart(event) {
      // Ensure select is clickable on mobile
      if (event.target.tagName === 'SELECT') {
        event.target.focus()
      }
    },
    async fetchTriggerTypes() {
      this.isLoadingTriggerTypes = true
      this.triggerTypeError = null

      try {
        const idToken = globalThis.localStorage?.getItem('idToken')
        const API_BASE = useApiV1BaseUrl()

        const headers = {
          'Content-Type': 'application/json',
        }

        if (idToken) {
          headers.Authorization = `Bearer ${idToken}`
        }

        // Create abort controller for timeout handling (if available)
        let controller = null
        let timeoutId = null
        if (globalThis.AbortController) {
          controller = new globalThis.AbortController()
          timeoutId = globalThis.setTimeout(() => controller.abort(), 10000) // 10 second timeout
        }

        const fetchOptions = {
          method: 'GET',
          headers: headers,
        }
        if (controller) {
          fetchOptions.signal = controller.signal
        }

        const response = await globalThis.fetch(`${API_BASE}/functions/trigger-types`, fetchOptions)
          .catch(fetchError => {
            // Handle network errors, timeouts, etc.
            if (fetchError.name === 'AbortError') {
              throw new Error('Request timed out. Please check your connection.')
            }
            throw new Error(`Network error: ${fetchError.message}`)
          })
          .finally(() => {
            if (timeoutId) {
              globalThis.clearTimeout(timeoutId)
            }
          })

        if (!response.ok) {
          // Handle HTTP error responses
          const errorText = await response.text().catch(() => response.statusText)
          throw new Error(`Failed to fetch trigger types: ${response.status} ${errorText}`)
        }

        const data = await response.json().catch(() => {
          // Handle JSON parsing errors
          throw new Error('Invalid response format from server')
        })

        // Handle API response structure: { status: "success", data: [{ id, type, description }] }
        if (data.status === 'success' && data.data && Array.isArray(data.data)) {
          this.triggerTypes = data.data

          // Ensure each item has required properties
          this.triggerTypes = this.triggerTypes.map(item => ({
            id: item.id || item,
            type: item.type || item.id || item,
            description: item.description || ''
          }))
        } else if (Array.isArray(data)) {
          // Handle direct array response
          this.triggerTypes = data.map(item => ({
            id: item.id || item,
            type: item.type || item.id || item,
            description: item.description || ''
          }))
        } else if (data.data && Array.isArray(data.data)) {
          // Handle nested data array
          this.triggerTypes = data.data.map(item => ({
            id: item.id || item,
            type: item.type || item.id || item,
            description: item.description || ''
          }))
        } else {
          throw new Error('Invalid response format from API')
        }

        // Ensure 'public' and 'private' are in the list (as fallback)
        const hasPublic = this.triggerTypes.some(t => (typeof t === 'object' ? t.id : t) === 'public')
        const hasPrivate = this.triggerTypes.some(t => (typeof t === 'object' ? t.id : t) === 'private')

        if (!hasPublic) {
          this.triggerTypes.unshift({
            id: 'public',
            type: 'Public',
            description: 'Function is accessible to the public internet'
          })
        }
        if (!hasPrivate) {
          this.triggerTypes.push({
            id: 'private',
            type: 'Private',
            description: 'Function requires authentication'
          })
        }

      } catch (error) {
        // Log error for debugging
        if (globalThis.console && globalThis.console.warn) {
          globalThis.console.warn('Could not load trigger types from API, using defaults:', error)
        }

        // Display friendly error message to user
        this.triggerTypeError = 'Could not load trigger types, using defaults'

        // Fallback to static list: ["public", "private"]
        this.triggerTypes = [
          { id: 'public', type: 'Public', description: 'Function is accessible to the public internet' },
          { id: 'private', type: 'Private', description: 'Function requires authentication' }
        ]

        // Ensure triggerType is set to default if not already set
        if (!this.triggerType || this.triggerType === '') {
          this.triggerType = 'public'
          this.saveToLocalStorage('triggerType', 'public')
        }
      } finally {
        this.isLoadingTriggerTypes = false
      }
    },
    saveToLocalStorage(key, value) {
      if (globalThis.localStorage) {
        globalThis.localStorage.setItem(key, value)
      }
    },
    syncDetails() {
      this.formError = ''
      const accessMode = normalizeFunctionAccessMode(this.access, this.triggerType)
      this.access = accessMode
      this.triggerType = accessMode
      builder.name = this.functionName
      builder.description = this.functionDesc
      builder.triggerType = accessMode
      this.saveToLocalStorage('funcName', this.functionName)
      this.saveToLocalStorage('funcDescription', this.functionDesc)
      this.saveToLocalStorage('triggerType', accessMode)
      this.saveToLocalStorage('access', accessMode)
    },
    goToCodeStep() {
      this.syncDetails()

      if (!this.functionName.trim()) {
        this.formError = 'Function name is required.'
        return
      }

      if (!this.functionDesc.trim()) {
        this.formError = 'Function description is required.'
        return
      }

      if (!this.triggerType) {
        this.formError = 'Trigger type is required.'
        return
      }

      this.currentStep = 'domainDeployment'
    },
    goBack() {
      if (this.currentStep === 'config') {
        this.$emit('back')
      } else if (this.currentStep === 'domainDeployment') {
        this.currentStep = 'config'
      } else if (this.currentStep === 'funcDesc') {
        this.currentStep = 'domainDeployment'
      } else if (this.currentStep === 'yamlUpload') {
        this.currentStep = 'funcDesc'
      } else if (this.currentStep === 'funcAnalyze') {
        this.currentStep = 'yamlUpload'
      }
    },
    saveSelections() {
      if (globalThis.localStorage) {
        globalThis.localStorage.setItem('runtime', this.runtime)
        globalThis.localStorage.setItem('event', this.event)
        globalThis.localStorage.setItem('integration', this.integration)
      }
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
  /* Mobile fixes */
  -webkit-appearance: menulist !important;
  -moz-appearance: menulist !important;
  appearance: menulist !important;
  touch-action: manipulation;
  -webkit-tap-highlight-color: rgba(0, 0, 0, 0.1);
  user-select: none;
  -webkit-user-select: none;
}

select:disabled {
  opacity: 0.6;
  cursor: not-allowed;
  pointer-events: none;
}

select:not(:disabled) {
  cursor: pointer;
  pointer-events: auto;
}

/* Ensure select is clickable on mobile */
@media (max-width: 768px) {
  select {
    min-height: 44px;
    /* iOS minimum touch target */
    font-size: 16px;
    /* Prevents zoom on iOS */
    padding: 12px;
  }

  select:focus {
    outline: none;
    border-color: #42489E;
  }
}
</style>
