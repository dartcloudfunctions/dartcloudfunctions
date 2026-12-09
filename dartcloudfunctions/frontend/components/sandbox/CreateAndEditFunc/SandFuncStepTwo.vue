<!-- Step 2 of Create Function -->
<script setup>
import { onMounted } from "vue";
import { useCodeMirror } from "../../../composables/useCodeMirror";
import { buildGeneratedFunctionSource } from "~/utils/functionDeployment";

// Initial code
const initialCode = buildGeneratedFunctionSource();

// Use CodeMirror composable
const {
  editorContainer,
  uploadedFileName,
  focusEditor,
  getCode,
  setCode,
  initEditor
} = useCodeMirror(initialCode);

// Initialize CodeMirror on mount
onMounted(() => {
  initEditor();
});

// Unified handleFileUpload for function files
const handleFileUpload = async (event) => {
  const file = event.target.files[0];
  if (!file) return;

  const text = await file.text();

  // Update CodeMirror content
  setCode(text);

  // Store content & filename in localStorage
  localStorage.setItem("uploadedFunctionContent", text);
  localStorage.setItem("uploadedFunctionName", file.name);

  // Update ref for filename display
  uploadedFileName.value = file.name;
};

// Save current function content
const saveFunction = () => {
  const currentCode = getCode();

  localStorage.setItem("uploadedFunctionContent", currentCode);
  localStorage.setItem("uploadedFunctionName", uploadedFileName.value || "main.dart");

  alert(`Function "${uploadedFileName.value || "main.dart"}" saved!`);
};

// Navigation events
const emit = defineEmits(["goBack", "goToEntFuncDesc"]);
const goBack = () => emit("goBack");
const goToEntFuncDesc = () => emit("goToEntFuncDesc");
</script>

<template>
  <div>
    <!-- Title & Steps -->
    <div class="grid grid-cols-1 gap-8">
      <h1 class="text-3xl font-bold">Create Functions</h1>
      <p class="text-gray-400 pt-2">
        Here you can manage and review your deployed and draft functions.
      </p>

      <div class="flex space-x-4 pt-6">
        <div class="bg-[#42489E] border border-blue-700 text-white rounded-lg px-6 py-3 font-semibold">
          Function Description
        </div>
        <div class="bg-blue-100 border border-blue-400 rounded-lg px-6 py-3 font-semibold">
          Create Function
        </div>
        <div class="border border-gray-300 rounded-lg px-6 py-3 text-gray-500">
          Function Deployment
        </div>
      </div>
    </div>

    <!-- Main Section -->
    <div class="p-12 grid grid-cols-1 md:grid-cols-2 gap-8">
      <!-- Left Column - Buttons -->
      <div class="flex flex-col space-y-4">
        <button @click="focusEditor"
          class="px-4 py-2 border border-gray-300 font-semibold rounded-lg hover:bg-gray-200">
          Input Functions
        </button>

        <button @click="$refs.fileInput.click()"
          class="px-4 py-2 border border-gray-300 font-semibold rounded-lg hover:bg-gray-200">
          Upload Functions
        </button>
        <input type="file" ref="fileInput" @change="handleFileUpload" accept=".dart,.txt" class="hidden" />
      </div>

      <!-- Right Column - CodeMirror -->
      <div class="flex flex-col">
        <h2 class="text-xl font-semibold text-gray-700 mb-2">Input Functions</h2>

        <div v-if="uploadedFileName" class="text-sm text-gray-500 mb-2">
          Editing: {{ uploadedFileName }}
        </div>

        <!-- Editor mounts here -->
        <div ref="editorContainer" class="border rounded-lg h-80 resize-y overflow-auto"></div>

        <div class="flex justify-end mt-2">
          <button @click="saveFunction"
            class="px-4 py-2  hover:bg-gray-200 border border-gray-200 font-semibold rounded-lg">
            Save Function
          </button>
        </div>
      </div>
    </div>

    <!-- Navigation Buttons -->
    <div class="flex pt-6 col-span-2 space-x-2">
      <button @click="goBack" class="px-6 py-3 bg-gray-200 text-gray-600 hover:bg-gray-300 font-semibold rounded-lg">
        Back
      </button>
      <button @click="goToEntFuncDesc"
        class="px-6 py-3 bg-[#42489E] hover:bg-cyan-700 text-white font-semibold rounded-lg">
        Continue
      </button>
    </div>
  </div>
</template>
