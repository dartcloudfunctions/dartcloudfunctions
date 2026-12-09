<template>
  <div class="p-8">
    <!-- Top Section - Title and Cards -->
    <div class="flex justify-between items-center mb-8">
      <h1 class="text-3xl font-bold">Function Name: {{ functionName }}</h1>
    </div>

    <div class="grid grid-cols-1 lg:grid-cols-2 gap-8">
      <!-- Left Card -->
      <div class="p-6 border border-gray-300 rounded-lg space-y-6">
        <div class="grid grid-cols-2 pb-2">
          <h2 class="text-xl font-semibold text-gray-700">Code Preview</h2>
          <div class="flex space-x-4">
            <button class="px-6 bg-[#42489E] text-white font-semibold rounded-lg hover:bg-cyan-700">Review Analyze</button>
            <button @click="copyCode" class="px-4 py-2 text-black rounded-lg">
              <svg xmlns="http://www.w3.org/2000/svg" fill="none" viewBox="0 0 24 24" stroke="currentColor" class="w-6 h-6">
                <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M14 2H6a2 2 0 00-2 2v12a2 2 0 002 2h12a2 2 0 002-2V8l-6-6z" />
              </svg>
            </button>
          </div>
        </div>

        <div class="border-t border-gray-300 pb-3"></div>

        <div class="space-y-4 p-4">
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

      <!-- Right Card -->
      <div class="p-6 border border-gray-300 rounded-lg">
        <div class="flex space-x-4 mb-6">
          <button @click="setActiveSection('functionDescription')" class="w-full py-2 text-center rounded-lg">Function Description</button>
          <button @click="setActiveSection('domainAllowlist')" class="w-full py-2 text-center rounded-lg">Domain Allowlist</button>
          <button @click="setActiveSection('functionConfiguration')" class="w-full py-2 text-center rounded-lg">Function Configuration</button>
        </div>

        <div v-if="activeSection === 'functionDescription'">
          <div class="mt-4">
            <label class="block font-semibold">Function Name</label>
            <input v-model="functionName" class="border border-gray-300 rounded-lg p-2 w-full mt-2" type="text" />

            <label class="block font-semibold mt-4">Description</label>
            <textarea v-model="description" class="border border-gray-300 rounded-lg p-2 w-full mt-2" rows="5"></textarea>
          </div>
        </div>

        <div v-if="activeSection === 'domainAllowlist'">
          <div class="mt-4">
            <label class="block font-semibold">Trigger Type</label>
            <select v-model="triggerType" class="border border-gray-300 rounded-lg p-2 w-full mt-2">
              <option v-for="type in triggerTypeOptions" :key="type.id" :value="type.id">{{ type.name }}</option>
            </select>

            <label class="block font-semibold mt-4">Domain</label>
            <select v-model="domain" class="border border-gray-300 rounded-lg p-2 w-full mt-2">
              <option v-for="d in domainOptions" :key="d.id" :value="d.id">{{ d.name }}</option>
            </select>
          </div>
        </div>

        <div v-if="activeSection === 'functionConfiguration'">
          <div class="mt-4">
            <label class="block font-semibold">Runtime</label>
            <select v-model="runtime" class="border border-gray-300 rounded-lg p-2 w-full mt-2">
              <option v-for="r in runtimeOptions" :key="r.id" :value="r.id">{{ r.name }}</option>
            </select>

            <label class="block font-semibold mt-4">Event Templates</label>
            <select v-model="eventTemplate" class="border border-gray-300 rounded-lg p-2 w-full mt-2">
              <option v-for="tpl in eventTemplates" :key="tpl.id" :value="tpl.id">{{ tpl.name }}</option>
            </select>

            <label class="block font-semibold mt-4">Enhanced Templates</label>
            <textarea class="border border-gray-300 rounded-lg p-2 w-full mt-2" rows="5"></textarea>

            <label class="block font-semibold mt-4">Integration Templates</label>
            <select v-model="integrationTemplate" class="border border-gray-300 rounded-lg p-2 w-full mt-2">
              <option v-for="tpl in integrationTemplates" :key="tpl.id" :value="tpl.id">{{ tpl.name }}</option>
            </select>

            <label class="block font-semibold mt-4">Secret Providers</label>
            <select v-model="secretProviders" class="border border-gray-300 rounded-lg p-2 w-full mt-2">
              <option v-for="provider in secretProviderOptions" :key="provider.id" :value="provider.id">{{ provider.name }}</option>
            </select>

            <label class="block font-semibold mt-4">Environment Variables</label>
            <textarea v-model="envVariables" class="border border-gray-300 rounded-lg p-2 w-full mt-2" rows="4"></textarea>

            <button @click="addNewVariable" class="mt-4 px-6 py-2 bg-blue-600 text-white font-semibold rounded-lg hover:bg-blue-700">Add New Variables</button>
          </div>
        </div>

        <div class="border-t border-gray-300 mt-6"></div>

        <div class="mt-8">
          <div class="font-semibold">Output:</div>
          <div class="mt-2 bg-gray-100 p-4 rounded-lg"></div>
        </div>
      </div>
    </div>

    <!-- Bottom Buttons -->
    <div class="pt-4"></div>
    <div class="flex justify-end space-x-4 mt-8">
      <button @click="close" class="px-6 py-3 bg-gray-200 text-gray-600 hover:bg-gray-300 font-semibold rounded-lg">Close</button>
      <div class="pr-2"></div>
      <button @click="save" class="px-6 py-3 bg-[#42489E] hover:bg-cyan-700 text-white font-semibold rounded-lg">Save</button>
    </div>
  </div>
</template>

<script>
export default {
  data() {
    return {
      functionId: null,
      functionName: "",
      description: "",
      triggerType: "",
      domain: "",
      runtime: "",
      eventTemplate: "",
      integrationTemplate: "",
      secretProviders: "",
      envVariables: "",
      activeSection: "functionDescription",
      triggerTypeOptions: [],
      domainOptions: [],
      runtimeOptions: [],
      eventTemplates: [],
      integrationTemplates: [],
      secretProviderOptions: [],
    };
  },
  mounted() {
    this.functionId = this.$route.params.id;
    this.fetchFunctionData();
    this.fetchSelectOptions();
  },
  methods: {
    async fetchSelectOptions() {
      this.triggerTypeOptions = await this.fetchOptions("/api/v1/trigger-type");
      this.domainOptions = await this.fetchOptions("/api/v1/domains");
      this.runtimeOptions = await this.fetchRuntimeOptions();
      this.eventTemplates = await this.fetchOptions("/api/v1/event-templates");
      this.integrationTemplates = await this.fetchOptions("/api/v1/integration-templates");
      this.secretProviderOptions = await this.fetchOptions("/api/v1/secret-providers");
    },
    async fetchRuntimeOptions() {
      try {
        const res = await fetch("/api/v1/runtimes");
        if (!res.ok) throw new Error("Failed to fetch runtime versions");
        const data = await res.json();
        return data.supported || [];
      } catch (e) {
        console.error("Error fetching runtime versions", e);
        return [];
      }
    },
    async fetchOptions(url) {
      try {
        const res = await fetch(url);
        return await res.json();
      } catch (e) {
        console.error(`Error fetching from ${url}`, e);
        return [];
      }
    },
    async fetchFunctionData() {
      try {
        const res = await fetch(`/api/functions/${this.functionId}`);
        if (!res.ok) throw new Error("Failed to fetch");
        const data = await res.json();
        this.functionName = data.name || "";
        this.description = data.description || "";
        this.triggerType = data.triggerType || "";
        this.domain = data.domain || "";
        this.runtime = data.runtime || "";
        this.eventTemplate = data.eventTemplate || "";
        this.integrationTemplate = data.integrationTemplate || "";
        this.secretProviders = data.secretProviders || "";
        this.envVariables = data.envVariables || "";
      } catch (err) {
        console.error("Fetch error:", err);
      }
    },
    async save() {
      try {
        const payload = {
          name: this.functionName,
          description: this.description,
          triggerType: this.triggerType,
          domain: this.domain,
          runtime: this.runtime,
          eventTemplate: this.eventTemplate,
          integrationTemplate: this.integrationTemplate,
          secretProviders: this.secretProviders,
          envVariables: this.envVariables,
        };

        const res = await fetch(`/api/functions/${this.functionId}`, {
          method: "PUT",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify(payload),
        });

        if (!res.ok) throw new Error("Failed to save");
        alert("Function updated successfully!");
      } catch (err) {
        console.error("Save error:", err);
        alert("Failed to save function.");
      }
    },
    setActiveSection(section) {
      this.activeSection = section;
    },
    copyCode() {
      const code = `// Copyable code example below: ...`;
      navigator.clipboard.writeText(code).then(() => alert("Code copied to clipboard!"));
    },
    close() {
      this.$emit("close");
    },
    addNewVariable() {
      alert("Add new variable");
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
