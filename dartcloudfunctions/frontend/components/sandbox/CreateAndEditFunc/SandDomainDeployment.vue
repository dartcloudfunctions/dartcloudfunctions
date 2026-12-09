<!-- Step 2 of Create Function-->
<template>
  <div>
    <!-- Title & Steps -->
    <div class="grid grid-cols-1 gap-8">
      <h1 class="text-3xl font-bold">Create Functions</h1>
      <p class="text-gray-400 pt-2">Here you can manage and review your deployed and draft functions.</p>

      <div class="flex space-x-4 pt-6">
        <div class="bg-[#42489E] border border-blue-700 text-white rounded-lg px-6 py-3 font-semibold">
          Function Configuration
        </div>
        <div class="bg-blue-100 border border-blue-400 rounded-lg px-6 py-3 font-semibold">Domain Deployment</div>
        <div class="border border-gray-300 rounded-lg px-6 py-3 text-gray-500">Function Description</div>
      </div>
    </div>

    <!-- Main Section -->
    <div class="p-12 grid grid-cols-1 md:grid-cols-2 gap-8">
      <!-- Left Column - Domain Deployment -->
      <div>
        <h2 class="text-2xl font-bold text-gray-700">Domain Deployment</h2>

        <!-- Trigger Type -->
        <h3 class="text-gray-400 pt-4">Trigger Type</h3>
        <select v-model="triggerType" class="w-full p-3 pt-2 border rounded-lg bg-gray-100 text-gray-700 no-outline">
          <option value="private">Private</option>
          <option value="public">Public</option>
        </select>

        <!-- Domains (Copyable) -->
        <h3 class="text-gray-400 pt-6">Domains</h3>
        <div class="relative w-full  pl-2 bg-gray-100 text-gray-700 flex items-center rounded-lg">
          <input ref="domainField" v-model="domainUrl" class="bg-transparent w-full outline-none text-xs" readonly />
          <button @click="copyCode" class="px-4 py-2 text-black rounded-lg">
            <svg xmlns="http://www.w3.org/2000/svg" fill="none" viewBox="0 0 24 24" stroke="currentColor"
              class="w-6 h-6">
              <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2"
                d="M14 2H6a2 2 0 00-2 2v12a2 2 0 002 2h12a2 2 0 002-2V8l-6-6z" />
            </svg>
          </button>
        </div>

        <!-- Alert Checkbox -->
        <div class="flex items-center pt-4">
          <input type="checkbox" v-model="addAlert" class="">
          <div class="pl-2"></div>
          <label class="text-gray-400">Add Alert to my function</label>
        </div>
      </div>

      <!-- Right Column - Code Preview -->
      <div>
        <h2 class="text-xl font-semibold text-gray-700">Preview</h2>
        <p class="text-gray-500 text-sm pb-2">Code preview</p>
        <pre class="pt-4 p-8 bg-transparent rounded-lg overflow-x-auto whitespace-nowrap">
          <span class="text-gray-400">1</span> function updateGutters(cm) {
          <span class="text-gray-400">2</span>   var gutters = cm.display.gutters;
          <span class="text-gray-400">3</span>   var specs = cm.options.gutters;
          <span class="text-gray-400">4</span>   removeChildren(gutters);
          <span class="text-gray-400">5</span>   for (var i = 0; i . specs.length; i++) {
          <span class="text-gray-400">6</span>     var gutterClass = specs[i];
          <span class="text-gray-400">7</span>     var gElt = gutters.appendChild(document.createElement("div"));
          <span class="text-gray-400">8</span>   }
          <span class="text-gray-400">9</span> }
        </pre>
      </div>

      <!-- Navigation Buttons -->
      <div class="flex pt-6">
        <button @click="goBack" class="px-6 py-3 bg-gray-200 text-gray-600 hover:bg-gray-300 font-semibold rounded-lg">
          Back
        </button>
        <div class="pr-2"></div>
        <button @click="goToSandFuncDesc"
          class="px-6 py-3 bg-[#42489E] hover:bg-cyan-700 text-white font-semibold rounded-lg">
          Continue
        </button>
      </div>
    </div>
  </div>
</template>

<script>
export default {
  data() {
    return {
      triggerType: "private",
      domainUrl: "https://CloudfunctionsFunctionName.com",
      addAlert: false,
    };
  },
  methods: {
    copyCode() {
      navigator.clipboard.writeText(this.domainUrl);
      alert("Domain copied to clipboard!");
    },
    goBack() {
      this.$emit("goBack"); // Notify parent to show the previous step
    },
    goToSandFuncDesc() {
      this.$emit("goToSandFuncDesc"); // Notify parent to show the next step
    },
  },
};
</script>

<style scoped>
pre {
  font-family: monospace;
  white-space: pre-wrap;
  border: 1px solid #ddd;
  padding: 12px;
}

/* Forcefully remove outline from dropdowns */
select {
  outline: none !important;
  border: 1px solid #ccc !important;
  box-shadow: none !important;
}

select:focus {
  outline: none !important;
  border: 1px solid #aaa !important;
  box-shadow: none !important;
}

/* Force horizontal scroll for smaller screens */
@media (max-width: 768px) {
  .p-12 {
    overflow-x: auto;
  }
}
</style>
