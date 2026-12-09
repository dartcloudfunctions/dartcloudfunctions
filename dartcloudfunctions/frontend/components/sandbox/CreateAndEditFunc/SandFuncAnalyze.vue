<template>
  <div class="p-8">
    <!-- Top Section - Title and Cards -->
    <div class="flex justify-between items-center mb-8">
      <!-- Function Name Title -->
      <h1 class="text-3xl font-bold">Function Name: {{ functionName }}</h1>
    </div>

    <div class="grid grid-cols-1 lg:grid-cols-2 gap-8">
      <!-- Left Card - Code Preview and Review Button -->
      <div class="p-6 border border-gray-300 rounded-lg space-y-6">
        <div class="grid grid-cols-2 pb-2">
          <h2 class="text-xl font-semibold text-gray-700">Code Preview</h2>
          <!-- Review Analyze Button and Copyable Code Button (Icon for Copy) -->
          <div class="flex space-x-4">
            <button class="px-6 bg-[#42489E] text-white font-semibold rounded-lg hover:bg-cyan-700">
              Review Analyze
            </button>
            <button @click="copyCode" class="px-4 py-2 text-black rounded-lg">
              <svg xmlns="http://www.w3.org/2000/svg" fill="none" viewBox="0 0 24 24" stroke="currentColor"
                class="w-6 h-6">
                <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2"
                  d="M14 2H6a2 2 0 00-2 2v12a2 2 0 002 2h12a2 2 0 002-2V8l-6-6z" />
              </svg>
            </button>
          </div>
        </div>

        <!-- Horizontal Line Below Code Preview -->
        <div class="border-t border-gray-300 pb-3"></div>

        <!-- Right Column - Code Preview -->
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

      <!-- Right Card - Three Sections (Function Configuration, Domain Allowlist, and Function Description) -->
      <div class="p-6 border border-gray-300 rounded-lg">
        <!-- Section Buttons -->
        <div class="flex space-x-4 mb-6">
          <button @click="setActiveSection('functionDescription')" class="w-full py-2 text-center rounded-lg">
            Function Description
          </button>
          <button @click="setActiveSection('domainAllowlist')" class="w-full py-2 text-center  rounded-lg">
            Domain Allowlist
          </button>
          <button @click="setActiveSection('functionConfiguration')" class="w-full py-2 text-center  rounded-lg">
            Function Configuration
          </button>
        </div>

        <!-- Section Content -->
        <div v-if="activeSection === 'functionDescription'">

          <div class="mt-4">
            <label class="block font-semibold">Function Name</label>
            <input v-model="functionName" class="border border-gray-300 rounded-lg p-2 w-full mt-2" type="text" />

            <label class="block font-semibold mt-4">Description</label>
            <textarea v-model="description" class="border border-gray-300 rounded-lg p-2 w-full mt-2"
              rows="5"></textarea>
          </div>
        </div>

        <div v-if="activeSection === 'domainAllowlist'">

          <div class="mt-4">
            <label class="block font-semibold">Trigger Type</label>
            <select v-model="triggerType" class="border border-gray-300 rounded-lg p-2 w-full mt-2">
              <option value="option1">Option 1</option>
              <option value="option2">Option 2</option>
            </select>

            <label class="block font-semibold mt-4">Domain</label>
            <select v-model="domain" class="border border-gray-300 rounded-lg p-2 w-full mt-2">
              <option value="domain1">Domain 1</option>
              <option value="domain2">Domain 2</option>
            </select>
          </div>
        </div>

        <div v-if="activeSection === 'functionConfiguration'">

          <div class="mt-4">
            <label class="block font-semibold">Runtime</label>
            <select v-model="runtime" class="border border-gray-300 rounded-lg p-2 w-full mt-2">
              <option value="nodejs">Node.js</option>
              <option value="python">Python</option>
            </select>

            <label class="block font-semibold mt-4">Event Templates</label>
            <select v-model="eventTemplate" class="border border-gray-300 rounded-lg p-2 w-full mt-2">
              <option value="template1">Template 1</option>
              <option value="template2">Template 2</option>
            </select>

            <label class="block font-semibold mt-4">Enhanced Templates</label>
            <textarea class="border border-gray-300 rounded-lg p-2 w-full mt-2" rows="5"></textarea>

            <label class="block font-semibold mt-4">Integration Templates</label>
            <select v-model="integrationTemplate" class="border border-gray-300 rounded-lg p-2 w-full mt-2">
              <option value="integration1">Integration 1</option>
              <option value="integration2">Integration 2</option>
            </select>

            <label class="block font-semibold mt-4">Secret Providers</label>
            <select v-model="secretProviders" class="border border-gray-300 rounded-lg p-2 w-full mt-2">
              <option value="secret1">Secret 1</option>
              <option value="secret2">Secret 2</option>
            </select>

            <label class="block font-semibold mt-4">Environment Variables</label>
            <select v-model="envVariables" class="border border-gray-300 rounded-lg p-2 w-full mt-2">
              <option value="env1">Environment 1</option>
              <option value="env2">Environment 2</option>
            </select>

            <button @click="addNewVariable"
              class="mt-4 px-6 py-2 bg-blue-600 text-white font-semibold rounded-lg hover:bg-blue-700">
              Add New Variables
            </button>
          </div>
        </div>

        <!-- Horizontal Line Below Sections -->
        <div class="border-t border-gray-300 mt-6"></div>

        <!-- Output and Empty Row -->
        <div class="mt-8">
          <div class="font-semibold">Output:</div>
          <div class="mt-2 bg-gray-100 p-4 rounded-lg">
            <!-- Output content here -->
          </div>
        </div>
      </div>
    </div>

    <!-- Bottom Buttons -->
    <div class="pt-4"></div>
    <div class="flex justify-end space-x-4 mt-8">
      <button @click="close" class="px-6 py-3 bg-gray-200 text-gray-600 hover:bg-gray-300 font-semibold rounded-lg ">
        Close
      </button>
      <div class="pr-2"></div>
      <button @click="save" class="px-6 py-3 bg-[#42489E] hover:bg-cyan-700 text-white font-semibold rounded-lg ">
        Save
      </button>
    </div>
  </div>
</template>

<script>
import axios from "axios";
import { useApiV1BaseUrl } from '~/composables/useApiBaseUrl'

export default {
  data() {
    return {
      functionName: localStorage.getItem("funcName") || "",
      description: localStorage.getItem("funcDescription") || "",
      triggerType: "", // Domain Allowlist - Trigger Type
      domain: "", // Domain Allowlist - Domain
      runtime: "", // Function Configuration - Runtime
      eventTemplate: "", // Function Configuration - Event Templates
      integrationTemplate: "", // Function Configuration - Integration Templates
      secretProviders: "", // Function Configuration - Secret Providers
      envVariables: "", // Function Configuration - Environment Variables
      activeSection: "functionDescription", // Active section for tabs
      loading: false,
      errorMessage: "",
      successMessage: "",
    };
  },

  methods: {
    setActiveSection(section) {
      this.activeSection = section;
    },

    copyCode() {
      const code = `// Copyable code example below: ...`;
      navigator.clipboard.writeText(code).then(() => {
        alert("Code copied to clipboard!");
      });
    },

    close() {
      this.$emit("close");
    },

    sanitizePubspecName(name) {
      const s = (name || "my_function").trim().toLowerCase();
      const safe = s.replace(/[^a-z0-9_]/g, "_").replace(/_+/g, "_");
      return safe.replace(/^_+|_+$/g, "") || "my_function";
    },

    async save() {
      const idToken = localStorage.getItem("idToken");
      const projectData = JSON.parse(
        localStorage.getItem("project_created") || "null"
      );
      const triggerType = localStorage.getItem("triggerType") || null;
      const access = localStorage.getItem("access") || "private";

      if (!idToken) {
        alert("Please login before creating a function.");
        return;
      }

      if (!projectData?.id) {
        alert("No active project found. Please create/select a project first.");
        return;
      }

      if (!this.functionName?.trim()) {
        alert("Please enter a function name.");
        return;
      }

      const codePayload = (localStorage.getItem("uploadedFunctionContent") || "").trim();
      const dockerPayload = (localStorage.getItem("uploadedDockerContent") || "").trim();
      if (!codePayload || !dockerPayload) {
        alert(
          "Missing function code or Docker file. Complete the earlier steps and save both files."
        );
        return;
      }

      this.loading = true;
      this.errorMessage = "";
      this.successMessage = "";

      const pkg = this.sanitizePubspecName(this.functionName);
      const pubspec_yaml = `name: ${pkg}\nenvironment:\n  sdk: ^3.0.0\ndependencies:\n  shelf: ^1.4.0\n`;

      try {
        const response = await axios.post(
          `${useApiV1BaseUrl()}/functions`,
          {
            project_id: projectData.id,
            name: this.functionName.trim(),
            description: this.description || "",
            access_management: access,
            pubspec_yaml,
            code_file: codePayload,
            docker_file: dockerPayload,
            ...(triggerType ? { trigger_type: triggerType } : {}),
          },
          {
            headers: {
              Authorization: `Bearer ${idToken}`,
              "Content-Type": "application/json",
            },
          }
        );

        this.successMessage = "Function created successfully.";
        localStorage.setItem(
          "function_created",
          JSON.stringify(response.data.data)
        );

        alert("Function created successfully!");
      } catch (error) {
        console.error("Error creating function:", error);
        this.errorMessage =
          error.response?.data?.error?.message ||
          error.response?.data?.message ||
          "Failed to create function.";
        alert(this.errorMessage);
      } finally {
        this.loading = false;
      }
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
