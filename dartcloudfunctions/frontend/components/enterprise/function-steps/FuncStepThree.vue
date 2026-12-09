<!-- Step 3 of Create Function-->
<script setup>
import axios from "axios";
import { useApiV1BaseUrl } from "~/composables/useApiBaseUrl";
import { useCodeMirror } from "../../../composables/useCodeMirror";
import { ref, onMounted, watch } from "vue";
import { useFunctionBuilder } from "~/composables/useFunctionBuilder";
import { buildGeneratedDockerfile } from "~/utils/functionDeployment";

const builder = useFunctionBuilder()

//
// Initial Docker template
const defaultCode = buildGeneratedDockerfile(
  builder.runtime || localStorage.getItem("runtimeVersion") || "",
  localStorage.getItem("uploadedFunctionName") || "main.dart",
);

const initialCode = builder.docker || localStorage.getItem("uploadedDockerContent") || defaultCode;

// CodeMirror
const {
  editorContainer,
  uploadedFileName,
  code,
  focusEditor,
  getCode,
  setCode,
} = useCodeMirror(initialCode);

const showEnt = ref(false);
const errorMessage = ref("");
const saveMessage = ref("");

watch(
  code,
  (newCode) => {
    builder.docker = newCode;
    localStorage.setItem("uploadedDockerContent", newCode);
  },
);

onMounted(() => {
  const savedName = localStorage.getItem("uploadedDockerName");
  if (savedName) uploadedFileName.value = savedName;
});


// Upload file
const handleFileUpload = async (event) => {
  const file = event.target.files[0];
  if (!file) return;

  const text = await file.text();
  setCode(text);
  uploadedFileName.value = file.name;
  builder.docker = text;

  localStorage.setItem("uploadedDockerContent", text);
  localStorage.setItem("uploadedDockerName", file.name);
};


// Save Docker
const saveFunction = async () => {
  try {
    errorMessage.value = "";
    saveMessage.value = "";

    const currentCode = getCode();
    const fileName = uploadedFileName.value || "Dockerfile";

    if (!currentCode.trim()) {
      errorMessage.value = "Dockerfile is required.";
      return;
    }

    if (!currentCode.trim().startsWith("FROM")) {
      errorMessage.value = "Dockerfile must start with FROM.";
      return;
    }

    builder.docker = currentCode;

    const projectData = JSON.parse(localStorage.getItem("project_created") || "null");

    if (!projectData?.id) {
      errorMessage.value = "No active project found. Please select a project first.";
      return;
    }

    const blob = new Blob([currentCode], { type: "text/plain" });
    const file = new File([blob], fileName);

    const base = useApiV1BaseUrl();
    const idToken = localStorage.getItem("idToken");

    const provider = localStorage.getItem("selectedProvider")

    if (!provider) {
      errorMessage.value = "Please select a provider first."
      return
    }

    const formData = new FormData();
    formData.append("file", file);
    formData.append("projectId", projectData.id);
    formData.append("provider", provider)

    if (!provider) {
      errorMessage.value = "Please select a provider first."
      return
    }

    await axios.post(`${base}/functions/upload/docker`, formData, {
      headers: {
        Authorization: `Bearer ${idToken}`,
      },
    });

    saveMessage.value = `Docker file "${fileName}" saved.`;

  } catch (err) {
    console.error("Docker upload error:", err.response?.data || err.message);
    errorMessage.value = err.response?.data?.error?.message || "Failed to save Dockerfile.";
  }
};


// Navigation
const emit = defineEmits(["goBack", "goToFuncAnalyze"]);

const goBack = () => emit("goBack");

const goToFuncAnalyze = () => {
  const docker = getCode().trim()
  errorMessage.value = "";

  if (!docker) {
    errorMessage.value = "Dockerfile is required.";
    return;
  }

  if (!docker.startsWith("FROM")) {
    errorMessage.value = "Dockerfile must start with FROM.";
    return;
  }

  builder.docker = docker;
  localStorage.setItem("uploadedDockerContent", docker);
  if (!uploadedFileName.value) {
    uploadedFileName.value = "Dockerfile";
    localStorage.setItem("uploadedDockerName", uploadedFileName.value);
  }

  emit("goToFuncAnalyze");
};
</script>

<template>
  <div>
    <div v-if="!showEnt" class="grid grid-cols-1 gap-8">
      <h1 class="text-3xl font-bold">Configure Dockerfile</h1>
      <p class="text-gray-400">Define how the function image is built and started.</p>

      <div class="flex flex-wrap gap-3 pt-6">
        <div class="border bg-[#42489E] text-white border-gray-300 rounded-lg px-6 py-3 font-semibold">
          Details
        </div>
        <div class="border bg-[#42489E] text-white border-gray-300 rounded-lg px-6 py-3 font-semibold">
          Code
        </div>
        <div class="bg-blue-100 border border-blue-400 rounded-lg px-6 py-3 font-semibold">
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

    <div v-if="!showEnt" class="py-10 grid grid-cols-1 md:grid-cols-[280px_minmax(0,1fr)] gap-8">
      <div class="flex flex-col space-y-4">
        <button @click="focusEditor"
          class="px-4 py-2 border border-gray-300 font-semibold rounded-lg hover:bg-gray-200">
          Focus Editor
        </button>

        <button @click="$refs.fileInput.click()"
          class="px-4 py-2 border border-gray-300 font-semibold rounded-lg hover:bg-gray-200">
          Upload Docker File
        </button>
        <input type="file" ref="fileInput" @change="handleFileUpload" accept=".txt,.dockerfile,.Dockerfile"
          class="hidden" />
      </div>

      <div class="flex flex-col">
        <h2 class="text-xl font-semibold text-gray-700 mb-2">Dockerfile</h2>

        <div v-if="uploadedFileName" class="text-sm text-gray-500 mb-2">
          Editing: {{ uploadedFileName }}
        </div>

        <div ref="editorContainer" class="border rounded-lg h-80 resize-y overflow-auto"></div>

        <div class="flex justify-end mt-2">
          <button @click="saveFunction"
            class="px-4 py-2 border border-gray-200 hover:bg-gray-200 font-semibold rounded-lg">
            Save Docker File
          </button>
        </div>
        <p v-if="saveMessage" class="text-sm text-green-600 mt-2">{{ saveMessage }}</p>
      </div>
    </div>

    <p v-if="errorMessage" class="text-sm text-red-600 mb-4">{{ errorMessage }}</p>

    <div v-if="!showEnt" class="flex pt-6 space-x-2">
      <button @click="goBack" class="px-6 py-3 bg-gray-200 text-gray-600 hover:bg-gray-300 font-semibold rounded-lg">
        Back
      </button>
      <button @click="goToFuncAnalyze"
        class="px-6 py-3 bg-[#42489E] hover:bg-cyan-700 text-white font-semibold rounded-lg">
        Continue
      </button>
    </div>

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
