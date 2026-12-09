<template>
  <div class="container mx-auto px-4">
    <!-- Stepper Header -->
    <div v-if="currentStep === 'config'" class="grid grid-cols-1 gap-8">
      <h1 class="text-3xl font-bold">Create Functions</h1>
      <p class="text-gray-400 pt-2">Here you can manage and review your deployed and draft functions.</p>

      <div class="flex space-x-4 pt-6">
        <div class="bg-blue-100 rounded-lg px-6 py-3 font-semibold">Function Configuration</div>
        <div class="rounded-lg px-6 py-3 text-gray-500">Domain Deployment</div>
        <div class="rounded-lg px-6 py-3 text-gray-500">Function Description</div>
      </div>
    </div>

    <!-- Step 1: Function Configuration -->
    <div v-if="currentStep === 'config'" class="p-6 grid grid-cols-1 gap-8 md:grid-cols-2 md:gap-8">
      <div class="space-y-6 p-4">
        <h2 class="text-2xl font-bold text-gray-700">Function Configuration</h2>

        <!-- Runtime Dropdown -->
        <h3 class="text-gray-400 pt-4">Select Runtime Version</h3>
        <select v-model="formState.runtime"
          class="custom-select w-full px-3 py-2 pr-8 border-0 rounded-lg bg-gray-100 text-gray-700 focus:ring-0 focus:border-0">
          <option value="dart">Dart</option>
          <option value="nodejs">Node.js</option>
          <option value="python">Python</option>
        </select>

        <!-- Dart Runtime Version -->
        <h3 class="text-gray-400 pt-4 flex items-center gap-2">
          Dart Runtime Version
          <span
            title="Only the two currently supported Dart runtimes are selectable. Deprecated runtimes are surfaced separately by the runtime lifecycle API."
            class="cursor-pointer text-sm text-gray-500"></span>
        </h3>

        <select
          v-model="formState.dartRuntimeVersion"
          class="custom-select w-full px-3 py-2 pr-8 border-0 rounded-lg bg-gray-100 text-gray-700 focus:ring-0 focus:border-0"
        >
          <option
            v-for="runtimeOption in runtimeVersions.supported"
            :key="runtimeOption.version"
            :value="runtimeOption.version"
          >
            {{ runtimeOption.name }}
          </option>
        </select>

        <p v-if="runtimeVersionError" class="text-sm text-orange-500 mt-1">
          Could not load runtime versions, using defaults
        </p>
        <p v-else-if="selectedRuntimeNotice" class="text-sm text-gray-500 mt-1">
          {{ selectedRuntimeNotice }}
        </p>



        <!-- Event Templates -->
        <h3 class="text-gray-400 pt-6">Select Event Templates</h3>
        <select v-model="formState.event"
          class="custom-select w-full px-3 py-2 pr-8 border-0 rounded-lg bg-gray-100 text-gray-700 focus:ring-0 focus:border-0">
          <option value="no-event">No Event</option>
          <option value="http">HTTP Event</option>
          <option value="schedule">Scheduled Event</option>
        </select>

        <!-- Function Templates -->
        <h3 class="text-gray-400 pt-6">Function Templates</h3>
        <div class="overflow-y-auto h-48 py-4 space-y-4">
          <div class="bg-white border border-gray-300 p-4 rounded-lg shadow">
            <h4 class="font-semibold">Greeting Template</h4>
            <p class="text-gray-500 text-sm">lorem ipsum</p>
          </div>
          <div class="bg-white border border-gray-300 p-4 rounded-lg shadow">
            <h4 class="font-semibold">HTTP Template</h4>
            <p class="text-gray-500 text-sm">lorem ipsum</p>
          </div>
          <div class="bg-gray-200 border border-gray-300 p-4 rounded-lg shadow h-16"></div>
          <div class="bg-gray-200 border border-gray-300 p-4 rounded-lg shadow h-16"></div>
          <div class="bg-gray-200 border border-gray-300 p-4 rounded-lg shadow h-16"></div>
        </div>

        <!-- Integration Templates -->
        <h3 class="text-gray-400 pt-6">Integration Templates</h3>
        <select v-model="formState.integration"
          class="custom-select w-full px-3 py-2 pr-8 border-0 rounded-lg bg-gray-100 text-gray-700 focus:ring-0 focus:border-0">
          <option value="none">📌 None</option>
          <option value="firebase">Firebase</option>
          <option value="aws" disabled>AWS Lambda - Enhanced/Enterprise only</option>
        </select>
      </div>

      <!-- Code Preview -->
      <div class="space-y-4 p-4">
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
    </div>

    <!-- Navigation Buttons -->
<div class="col-span-2 flex pt-6" v-if="currentStep === 'config'">
  <button @click="handleContinue"
    class="px-4 py-2 bg-[#42489E] hover:bg-cyan-700 text-white font-semibold rounded-lg">
    Continue
  </button>
</div>


    <!-- Step 2 -->
    <StanDomainDeployment
      v-if="currentStep === 'domainDeployment'"
      @goBack="currentStep = 'config'"
      @goToStanFuncDesc="currentStep = 'funcDesc'"
    />
    <!-- Step 3 -->
    <StanFuncDesc
      v-if="currentStep === 'funcDesc'"
      @goBack="currentStep = 'domainDeployment'"
      @goToFuncAnalyze="currentStep = 'funcAnalyze'"
    />
    <!-- Step 4 -->
    <StanFuncAnalyze
      v-if="currentStep === 'funcAnalyze'"
      @goBack="currentStep = 'funcDesc'"
      @submit="submitToBackend"
    />
  </div>
</template>

<script>
import StanDomainDeployment from "./StanDomainDeployment.vue";
import StanFuncDesc from "./StanFuncDesc.vue";
import StanFuncAnalyze from "./StanFuncAnalyze.vue";
import { normalizeStoredRuntimeVersion } from "~/utils/functionDeployment";

export default {
  components: {
    StanDomainDeployment,
    StanFuncDesc,
    StanFuncAnalyze,
  },
  data() {
    return {
      currentStep: "config",
      formState: {
        runtime: localStorage.getItem("runtime") || "dart",
        event: localStorage.getItem("event") || "no-event",
        integration: localStorage.getItem("integration") || "none",
        dartRuntimeVersion: normalizeStoredRuntimeVersion(
          localStorage.getItem("dartRuntimeVersion") || ""
        ),
      },
      runtimeVersions: {
        default: "",
        supported: [],
        deprecating: [],
        disabled: []
      },
      runtimeVersionError: false,

    };
  },
  computed: {
    selectedRuntimeOption() {
      return (this.runtimeVersions.supported || []).find(
        (option) => option.version === this.formState.dartRuntimeVersion
      ) || null;
    },
    selectedRuntimeNotice() {
      return this.selectedRuntimeOption?.notes || "";
    },
  },
  async mounted() {
    try {
      const res = await fetch('/api/v1/runtimes');
      if (!res.ok) throw new Error('API failed');

      const data = await res.json();
      this.runtimeVersions = data;

      const selectable = data.supported || [];
      const defaultRuntime = data.default || selectable[0]?.version || "";
      const savedRuntime = normalizeStoredRuntimeVersion(
        this.formState.dartRuntimeVersion,
        defaultRuntime
      );

      this.formState.dartRuntimeVersion = selectable.some(
        (option) => option.version === savedRuntime
      )
        ? savedRuntime
        : defaultRuntime;
    } catch (e) {
      this.runtimeVersionError = true;

      // Fallback values
      this.runtimeVersions = {
        default: "3.12.2",
        supported: [
          {
            id: "3.12.2",
            name: "Default (3.12.2)",
            version: "3.12.2",
            notes: "Current default Dart runtime.",
          },
          {
            id: "3.11.0",
            name: "Supported (3.11.0)",
            version: "3.11.0",
            notes: "Previous supported Dart runtime.",
          },
        ],
        deprecating: [],
        disabled: []
      };

      this.formState.dartRuntimeVersion = "3.12.2";
    }
  },

  methods: {
    handleContinue() {
      this.saveSelections()
      this.currentStep = "domainDeployment"
    },
    saveSelections() {
      localStorage.setItem("runtime", this.formState.runtime)
      localStorage.setItem("event", this.formState.event)
      localStorage.setItem("integration", this.formState.integration)
      localStorage.setItem("dartRuntimeVersion", this.formState.dartRuntimeVersion)
    },
    async submitToBackend() {
      try {
        const response = await fetch('/api/submit', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify(this.formState)
        });
        const result = await response.json();
        console.log('Submitted successfully:', result);
      } catch (error) {
        console.error('Submission failed:', error);
      }
    }
  }
};
</script>

<style scoped>
pre {
  font-family: monospace;
  white-space: pre-wrap;
  border: 1px solid #ddd;
}

.custom-select {
  appearance: none;
  background-image: url("data:image/svg+xml;utf8,<svg fill='gray' height='20' viewBox='0 0 24 24' width='20' xmlns='http://www.w3.org/2000/svg'><path d='M7 10l5 5 5-5z'/></svg>");
  background-repeat: no-repeat;
  background-position: right 0.75rem center;
  background-size: 1.25rem;
}
</style>
