<template>
  <div>
    <!-- Header + Steps -->
    <div v-if="!showStan" class="grid grid-cols-1 gap-6">
      <h1 class="text-3xl font-bold">Create Functions</h1>
      <p class="text-gray-400">Here you can manage and review your deployed and draft functions.</p>

      <div class="flex gap-4">
        <div class="bg-[#42489E] text-white border border-gray-300 rounded-lg px-6 py-3">Function Configuration</div>
        <div class="bg-[#42489E] text-white border border-gray-300 rounded-lg px-6 py-3">Domain Allowlist</div>
        <div class="bg-blue-100 border border-blue-400 rounded-lg px-6 py-3 font-semibold">Function Description</div>
      </div>
    </div>

    <!-- Main Form Section -->
    <div v-if="!showStan" class="px-6 pt-10 grid grid-cols-1 md:grid-cols-2 gap-8">
      <!-- Left Column -->
      <div>
        <h2 class="text-2xl font-bold text-gray-700">Function Description</h2>
        <div class="space-y-6 pt-6">
          <!-- Function Name -->
          <div>
            <label class="block text-sm text-gray-400 font-semibold pb-1">Function Name</label>
            <input
              v-model="functionName"
              type="text"
              placeholder="Name"
              class="w-full px-3 py-2 border border-gray-300 rounded-lg text-sm focus:outline-none focus:ring-2 focus:ring-indigo-400"
            />
          </div>

          <!-- Description -->
          <div>
            <label class="block text-sm text-gray-400 font-semibold pb-1">Function Description</label>
            <textarea
              v-model="functionDescription"
              rows="5"
              class="w-full px-3 py-2 border border-gray-300 rounded-lg text-sm resize-none focus:outline-none focus:ring-2 focus:ring-indigo-400"
            ></textarea>
          </div>
        </div>
      </div>

      <!-- Right Column - Preview -->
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
      <div class="flex gap-4 pt-6 col-span-1 md:col-span-2">
        <button
          @click="goBack"
          class="px-6 py-3 bg-gray-200 text-gray-600 hover:bg-gray-300 font-semibold rounded-lg"
        >
          Back
        </button>
        <button
          @click="goToFuncAnalyze"
          class="px-6 py-3 bg-[#42489E] hover:bg-indigo-700 text-white font-semibold rounded-lg"
        >
          Create Function
        </button>
      </div>
    </div>

    <!-- Final Confirmation -->
    <div v-if="showStan" class="px-6 pt-10">
      <h2 class="text-2xl font-semibold text-green-700">Function Created Successfully!</h2>
      <p class="text-gray-500 pt-2">Your function has been created and is ready to deploy.</p>
    </div>
  </div>
</template>

<script>
export default {
  data() {
    return {
      functionDescription: "",
      functionName: "",
      showStan: false,
    };
  },
  methods: {
    goBack() {
      this.$emit("goBack");
    },
    goToFuncAnalyze() {
      localStorage.setItem("funcDescription", this.functionDescription);
      localStorage.setItem("funcName", this.functionName);
      this.$emit("goToFuncAnalyze");
    },
  },
};
</script>
