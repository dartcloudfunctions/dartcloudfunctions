<!-- Step 3 of Create Function-->
<script setup>
import { useCodeMirror } from "../../../composables/useCodeMirror";
import { buildGeneratedDockerfile, getStoredRuntimeVersion } from "~/utils/functionDeployment";

// Initial code
const initialCode = buildGeneratedDockerfile(
  getStoredRuntimeVersion(),
  localStorage.getItem("uploadedFunctionName") || "main.dart",
);

// Use the composable
const {
  editorContainer,
  uploadedFileName,
  focusEditor,
  getCode,
  setCode,
  initEditor
} = useCodeMirror(initialCode);

// Initialize editor on mount
initEditor();

// Unified handleFileUpload
const handleFileUpload = async (event) => {
  const file = event.target.files[0];
  if (!file) return;

  const text = await file.text();

  // Update CodeMirror content
  setCode(text);

  // Store content & filename in localStorage
  localStorage.setItem("uploadedDockerContent", text);
  localStorage.setItem("uploadedDockerName", file.name);

  // Update composable's uploadedFileName ref
  uploadedFileName.value = file.name;
};

// Save function from editor
const saveFunction = () => {
  const currentCode = getCode();

  // store Docker file content for read-only preview
  localStorage.setItem("uploadedDockerContent", currentCode);
  // Use the current uploadedFileName or default if empty
  localStorage.setItem("uploadedDockerName", uploadedFileName.value || "dockerfile");

  alert(`Docker file "${uploadedFileName.value || "dockerfile"}" saved!`);
};

// Emit navigation events
const emit = defineEmits(["goBack", "goToFuncAnalyze"]);
const goBack = () => emit("goBack");
const goToFuncAnalyze = () => emit("goToFuncAnalyze");
</script>

<template>
  <div>
    <div v-if="!showEnt" class="grid grid-cols-1 gap-8 ">
      <!-- Title -->
      <h1 class="text-3xl font-bold ">Create Functions</h1>
      <p class="text-gray-400">Here you can manage and review your deployed and draft functions.</p>

      <!-- Steps -->
      <div class="flex space-x-4 pt-6">
        <div class="border bg-[#42489E] text-white border-gray-300 rounded-lg px-6 py-3 text-gray-500">
          Function Description
        </div>
        <div class="border bg-[#42489E] text-white border-gray-300 rounded-lg px-6 py-3 text-gray-500">
          Create Function
        </div>
        <div class="bg-blue-100 border border-blue-400 rounded-lg px-6 py-3 font-semibold">
          Function Deployment
        </div>
      </div>
    </div>

    <div v-if="!showEnt" class="p-12 grid grid-cols-1 md:grid-cols-2 gap-8">
      <!-- Left Column - Buttons -->
      <div class="flex flex-col space-y-4">
        <button @click="focusEditor"
          class="px-4 py-2 border border-gray-300 font-semibold rounded-lg hover:bg-gray-200">
          Input Docker File
        </button>

        <button @click="$refs.fileInput.click()"
          class="px-4 py-2 border border-gray-300 font-semibold rounded-lg hover:bg-gray-200">
          Upload Docker File
        </button>
        <input type="file" ref="fileInput" @change="handleFileUpload" accept=".js,.txt,.dockerfile,.Dockerfile "
          class="hidden" />
      </div>

      <!-- Right Column - Editable CodeMirror -->
      <div class="flex flex-col">
        <h2 class="text-xl font-semibold text-gray-700 mb-2">Input Functions</h2>

        <!-- Filename display -->
        <div v-if="uploadedFileName" class="text-sm text-gray-500 mb-2">
          Editing: {{ uploadedFileName }}
        </div>

        <!-- CodeMirror container -->
        <div ref="editorContainer" class="border rounded-lg h-80 resize-y overflow-auto"></div>

        <!-- Save Function Button -->
        <div class="flex justify-end mt-2">
          <button @click="saveFunction"
            class="px-4 py-2 border border-gray-200 hover:bg-gray-200 font-semibold rounded-lg">
            Save Docker File
          </button>
        </div>
      </div>
    </div>

    <!-- Navigation Buttons -->
    <div v-if="!showEnt" class="flex pt-6 space-x-2">
      <button @click="goBack" class="px-6 py-3 bg-gray-200 text-gray-600 hover:bg-gray-300 font-semibold rounded-lg">
        Back
      </button>
      <button @click="goToFuncAnalyze"
        class="px-6 py-3 bg-[#42489E] hover:bg-cyan-700 text-white font-semibold rounded-lg">
        Continue
      </button>
    </div>

    <!-- Final Step -->
    <div v-if="showEnt">
      <h2 class="text-xl font-semibold text-gray-700">Function Created Successfully!</h2>
      <p class="text-gray-500 pt-2">Your function has been created and is ready to deploy.</p>
    </div>
  </div>
</template>

<style scoped>
.codemirror {
  font-family: monospace;
}

pre {
  font-family: monospace;
  white-space: pre-wrap;
  border: 1px solid #ddd;
  padding: 12px;
}

@media (max-width: 768px) {
  .p-12 {
    overflow-x: auto;
  }

  .grid-cols-1 {
    grid-template-columns: 1fr !important;
  }

  .grid-cols-1.md\:grid-cols-2 {
    grid-template-columns: 1fr !important;
  }
}
</style>
