<script setup>
import axios from "axios";
import { useApiV1BaseUrl } from "~/composables/useApiBaseUrl";
import { useCodeMirror } from "../../../composables/useCodeMirror";
import { ref, onMounted, watch } from "vue";
import { useFunctionBuilder } from "~/composables/useFunctionBuilder";
import { buildGeneratedPubspecYaml } from "~/utils/functionDeployment";

const builder = useFunctionBuilder()

// Initial YAML
const defaultCode = buildGeneratedPubspecYaml(
  builder.name || localStorage.getItem("funcName") || "my_function",
  builder.runtime || localStorage.getItem("runtimeVersion") || "",
);

const initialCode = builder.yaml || localStorage.getItem("uploadedYamlContent") || defaultCode;

// CodeMirror
const {
  editorContainer,
  uploadedFileName,
  code,
  focusEditor,
  getCode,
  setCode
} = useCodeMirror(initialCode);

const errorMessage = ref("");
const saveMessage = ref("");

onMounted(() => {
  const savedName = localStorage.getItem("uploadedYamlName");
  if (savedName) uploadedFileName.value = savedName;
});

watch(
  code,
  (newCode) => {
    builder.yaml = newCode;
    localStorage.setItem("uploadedYamlContent", newCode);
  },
);


// Upload YAML
const handleFileUpload = async (event) => {
  const file = event.target.files[0];
  if (!file) return;

  const text = await file.text();

  setCode(text);
  uploadedFileName.value = file.name;
  builder.yaml = text;

  localStorage.setItem("uploadedYamlContent", text);
  localStorage.setItem("uploadedYamlName", file.name);
};


// Save YAML
const saveYaml = async () => {
  try {
    errorMessage.value = "";
    saveMessage.value = "";

    const currentCode = getCode();
    const fileName = uploadedFileName.value || "pubspec.yaml";

    const validationError = validateYaml(currentCode);
    if (validationError) {
      errorMessage.value = validationError;
      return;
    }

    builder.yaml = currentCode;

    const projectData = JSON.parse(localStorage.getItem("project_created") || "null");

    if (!projectData?.id) {
      errorMessage.value = "No active project found. Please select a project first.";
      return;
    }

    const blob = new Blob([currentCode], { type: "text/plain" });
    const file = new File([blob], fileName);

    const formData = new FormData();
    formData.append("file", file);
    formData.append("projectId", projectData.id);

    const provider = localStorage.getItem("selectedProvider");

    if (!provider) {
      errorMessage.value = "Please select a provider first.";
      return;
    }

    formData.append("provider", provider);

    const base = useApiV1BaseUrl();
    const idToken = localStorage.getItem("idToken");

    const res = await axios.post(`${base}/functions/upload/yaml`, formData, {
      headers: {
        Authorization: `Bearer ${idToken}`,
      },
    });

    saveMessage.value = res.data?.message || `YAML file "${fileName}" saved.`;

  } catch (err) {
    console.error("YAML upload error:", err.response?.data || err.message);
    errorMessage.value = err.response?.data?.error?.message || "Failed to save pubspec.yaml.";
  }
};


// Navigation
const emit = defineEmits(["goBack", "goToDeploy"]);

const goBack = () => emit("goBack");

const validateYaml = (yaml = "") => {
  const trimmed = yaml.trim();

  if (!trimmed) return "pubspec.yaml is required.";
  if (!trimmed.includes("name:")) return "Invalid pubspec.yaml: missing package name.";
  if (!trimmed.includes("environment:")) return "Invalid pubspec.yaml: missing environment section.";
  if (!trimmed.includes("sdk:")) return "Invalid pubspec.yaml: missing sdk version.";

  return "";
};

const goToDeploy = () => {
  const yaml = getCode().trim()
  errorMessage.value = "";

  const validationError = validateYaml(yaml);
  if (validationError) {
    errorMessage.value = validationError;
    return;
  }

  builder.yaml = yaml;
  localStorage.setItem("uploadedYamlContent", yaml);
  if (!uploadedFileName.value) {
    uploadedFileName.value = "pubspec.yaml";
    localStorage.setItem("uploadedYamlName", uploadedFileName.value);
  }

  emit("goToDeploy");
};
</script>

<template>
  <div>

    <!-- Title -->
    <h1 class="text-3xl font-bold">Configure pubspec.yaml</h1>
    <p class="text-gray-400 pt-2">
      Provide the Dart package metadata and SDK constraints used during build.
    </p>

    <!-- Steps -->
    <div class="flex flex-wrap gap-3 pt-6">
      <div class="bg-[#42489E] text-white px-6 py-3 rounded-lg font-semibold">
        Details
      </div>
      <div class="bg-[#42489E] text-white px-6 py-3 rounded-lg font-semibold">
        Code
      </div>
      <div class="bg-[#42489E] text-white px-6 py-3 rounded-lg font-semibold">
        Dockerfile
      </div>
      <div class="bg-blue-100 border border-blue-400 px-6 py-3 rounded-lg font-semibold">
        pubspec.yaml
      </div>
      <div class="border px-6 py-3 rounded-lg text-gray-500 font-semibold">
        Review & Deploy
      </div>
    </div>

    <!-- Main Grid -->
    <div class="grid grid-cols-1 lg:grid-cols-[280px_minmax(0,1fr)] gap-8 mt-8">

      <!-- LEFT: Actions -->
      <div class="p-6 border border-gray-300 rounded-lg space-y-4">

        <button @click="focusEditor"
          class="w-full px-6 py-3 bg-gray-100 hover:bg-gray-200 text-gray-700 rounded-lg font-semibold">
          Focus Editor
        </button>

        <button @click="$refs.fileInput.click()"
          class="w-full px-6 py-3 bg-gray-100 hover:bg-gray-200 text-gray-700 rounded-lg font-semibold">
          Upload YAML
        </button>

        <input type="file" ref="fileInput" @change="handleFileUpload" accept=".yaml,.yml" class="hidden" />

        <!-- File Name -->
        <div v-if="uploadedFileName" class="text-sm text-gray-500">
          Editing: <span class="font-semibold">{{ uploadedFileName }}</span>
        </div>

      </div>

      <!-- RIGHT: Editor -->
      <div class="p-6 border border-gray-300 rounded-lg">
        <h2 class="text-xl font-semibold text-gray-700 mb-3">
          pubspec.yaml
        </h2>

        <div ref="editorContainer" class="border rounded-lg h-80 overflow-auto"></div>

        <button @click="saveYaml"
          class="mt-4 px-6 py-2 bg-[#42489E] hover:bg-cyan-700 text-white rounded-lg font-semibold">
          Save pubspec.yaml
        </button>
        <p v-if="saveMessage" class="text-sm text-green-600 mt-2">{{ saveMessage }}</p>
      </div>

    </div>

    <p v-if="errorMessage" class="text-sm text-red-600 mt-4">{{ errorMessage }}</p>

    <!-- Bottom Actions -->
    <div class="flex justify-end space-x-4 mt-8">
      <button @click="goBack" class="px-6 py-3 bg-gray-200 text-gray-600 hover:bg-gray-300 rounded-lg font-semibold">
        Back
      </button>

      <button @click="goToDeploy" class="px-6 py-3 bg-[#42489E] hover:bg-cyan-700 text-white rounded-lg font-semibold">
        Continue
      </button>
    </div>

  </div>
</template>
