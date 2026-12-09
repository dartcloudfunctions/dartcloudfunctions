<template>
  <div>
    <!-- Title & Steps -->
    <div class="grid grid-cols-1 gap-6">
      <h1 class="text-3xl font-bold">Create Functions</h1>
      <p class="text-gray-400">Here you can manage and review your deployed and draft functions.</p>

      <div class="flex gap-4">
        <div class="bg-[#42489E] border border-blue-700 text-white rounded-lg px-6 py-3 font-semibold">
          Function Configuration
        </div>
        <div class="bg-blue-100 border border-blue-400 rounded-lg px-6 py-3 font-semibold">
          Domain Deployment
        </div>
        <div class="border border-gray-300 rounded-lg px-6 py-3 text-gray-500">
          Function Description
        </div>
      </div>
    </div>

    <!-- Main Section -->
    <div class="px-6 pt-10 grid grid-cols-1 md:grid-cols-2 gap-8">
      <!-- Left Column -->
      <div>
        <h2 class="text-2xl font-bold text-gray-700">Domain Deployment</h2>

        <!-- Trigger Type -->
        <div class="pt-6">
          <label class="block text-sm text-gray-400 pb-1">Trigger Type</label>
          <select v-model="triggerType" class="w-full px-3 py-2 bg-gray-100 rounded-lg border border-gray-300 text-sm text-gray-700 focus:ring-2 focus:ring-indigo-400 focus:outline-none">
            <option value="private">Private</option>
            <option value="public">Public</option>
          </select>
        </div>

        <!-- Domain URL Copy -->
        <div class="pt-6">
          <label class="block text-sm text-gray-400 pb-1">Domains</label>
          <div class="flex items-center bg-gray-100 rounded-lg border border-gray-300 px-2">
            <input ref="domainField" v-model="domainUrl" class="bg-transparent w-full text-xs py-2 focus:outline-none" readonly />
            <button @click="copyCode" class="p-2 text-gray-600 hover:text-black">
              <svg xmlns="http://www.w3.org/2000/svg" fill="none" class="w-5 h-5" viewBox="0 0 24 24" stroke="currentColor">
                <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2"
                      d="M14 2H6a2 2 0 00-2 2v12a2 2 0 002 2h12a2 2 0 002-2V8l-6-6z" />
              </svg>
            </button>
          </div>
        </div>

        <!-- Alert Checkbox -->
        <div class="flex items-center pt-4 space-x-2">
          <input id="alert-checkbox" type="checkbox" v-model="addAlert" class="rounded border-gray-300 text-indigo-600 focus:ring-indigo-500" />
          <label for="alert-checkbox" class="text-sm text-gray-400">Add Alert to my function</label>
        </div>
      </div>

      <!-- Right Column - Code Preview -->
      <div>
        <h2 class="text-xl font-semibold text-gray-700">Preview</h2>
        <p class="text-gray-500 text-sm pb-2">Code preview</p>
        <pre class="bg-gray-100 text-sm text-gray-700 rounded-lg p-4 overflow-x-auto">
<span class="text-gray-400">1</span> function updateGutters(cm) {
<span class="text-gray-400">2</span>   var gutters = cm.display.gutters;
<span class="text-gray-400">3</span>   var specs = cm.options.gutters;
<span class="text-gray-400">4</span>   removeChildren(gutters);
<span class="text-gray-400">5</span>   for (var i = 0; i &lt; specs.length; i++) {
<span class="text-gray-400">6</span>     var gutterClass = specs[i];
<span class="text-gray-400">7</span>     var gElt = gutters.appendChild(document.createElement("div"));
<span class="text-gray-400">8</span>   }
<span class="text-gray-400">9</span> }
        </pre>
      </div>

      <!-- Navigation Buttons -->
      <div class="flex gap-4 col-span-1 md:col-span-2 pt-6">
        <button @click="goBack" class="px-6 py-3 bg-gray-200 text-gray-600 hover:bg-gray-300 font-semibold rounded-lg">
          Back
        </button>
        <button @click="goToStanFuncDesc"
          class="px-6 py-3 bg-[#42489E] hover:bg-indigo-700 text-white font-semibold rounded-lg">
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
      this.$emit("goBack");
    },
    goToStanFuncDesc() {
      this.$emit("goToStanFuncDesc");
    },
  },
};
</script>
