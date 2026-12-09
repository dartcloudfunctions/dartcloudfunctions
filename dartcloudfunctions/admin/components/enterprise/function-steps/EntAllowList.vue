<template>
  <div>
    <!-- Main content before switching components -->
    <div v-if="!showEnt" class="grid grid-cols-1 gap-8">
      <!-- Title -->
      <h1 class="text-3xl font-bold">Create Functions</h1>
      <p class="text-gray-200 mt-2">Here you can manage and review your deployed and draft functions.</p>

      <!-- Steps -->
      <div class="flex space-x-4 mt-6">
        <div class="bg-blue-100 border border-blue-400 rounded-lg px-6 py-3 font-semibold">Function Configuration</div>
        <div class="border border-gray-300 rounded-lg px-6 py-3 text-gray-500">Domain Allowlist</div>
        <div class="border border-gray-300 rounded-lg px-6 py-3 text-gray-500">Function Description</div>
      </div>
    </div>

    <div v-if="!showEnt" class="p-12 grid grid-cols-1 md:grid-cols-2 gap-8">
      <!-- Left Column - Configuration -->
      <div>
        <h2 class="text-2xl font-bold text-gray-700">Function Configuration</h2>
        <!-- Configuration fields go here -->
      </div>

      <!-- Right Column - Code Preview -->
      <div>
        <h2 class="text-xl font-semibold text-gray-700">Preview</h2>
        <pre class="mt-4 p-8 bg-gray-100 rounded-lg overflow-x-auto">
          // Example function
          function updateGutters(cm) {
            var gutters = cm.display.gutters;
            removeChildren(gutters);
            for (var i = 0; i  specs.length; i++) {
              var gutterClass = specs[i];
              var gElt = gutters.appendChild();
            }
          }
        </pre>
      </div>

      <!-- Navigation Buttons -->
      <div class="col-span-2 flex mt-6">
        <button @click="goBack"
          class="px-6 py-3 bg-gray-200 text-gray-600 hover:bg-gray-300 text-white font-semibold rounded-lg ">
          Back
        </button>
        <div class="pr-2"></div>
        <button @click="goToNextComponent"
          class="px-6 py-3 bg-blue-600 text-white font-semibold rounded-lg hover:bg-blue-700">
          Continue
        </button>
      </div>
    </div>

    <!-- Conditionally render EntCreateFunc.vue or EntFuncDesc.vue -->
    <div v-if="showEnt">
      <component :is="currentComponent" />
    </div>
  </div>
</template>

<script>
// Import the components for each step
import EntCreateFunc from '@/components/enterprise/function-steps/FuncStepOne.vue';
import EntFuncDesc from '@/components/enterprise/function-steps/FuncStepThree.vue';

export default {
  components: {
    EntCreateFunc,
    EntFuncDesc,
  },
  data() {
    return {
      runtime: "dart",
      event: "no-event",
      showEnt: false, // Controls whether the new component is displayed
      currentComponent: 'EntCreateFunc', // Initially show the EntCreateFunc component
    };
  },
  methods: {
    goToNextComponent() {
      // Switch to the next component (either EntFuncDesc or EntCreateFunc)
      if (this.currentComponent === 'EntCreateFunc') {
        this.currentComponent = 'EntFuncDesc';
      } else if (this.currentComponent === 'EntFuncDesc') {
        this.showEnt = true; // Done, show the next part (if needed)
      }
    },
    goBack() {
      // Go back to previous component or hide the content
      if (this.currentComponent === 'EntFuncDesc') {
        this.currentComponent = 'EntCreateFunc';
      } else {
        this.showEnt = false;  // Hide the current view if we're at the first step
      }
    },
  },
};
</script>

<style scoped>
pre {
  font-family: monospace;
  white-space: pre-wrap;
  border: 1px solid #ddd;
}
</style>
