<!-- Step 2 of Create Function -->
<script setup>
import { ref, onMounted, watch } from "vue";
import axios from "axios";
import { useCodeMirror } from "../../../composables/useCodeMirror";
import { useApiV1BaseUrl } from "~/composables/useApiBaseUrl";
import { useFunctionBuilder } from "~/composables/useFunctionBuilder";
import { filterAllowedProviders, providerLabel } from "~/utils/providerEntitlements";
import { normalizeStoredRuntimeVersion } from "~/utils/functionDeployment";

const builder = useFunctionBuilder()

const defaultCode = `import 'dart:io';

void main() async {
  final port = int.parse(
    Platform.environment['WEBSITES_PORT'] ??
    Platform.environment['PORT'] ??
    '8080'
  );

  final server = await HttpServer.bind(InternetAddress.anyIPv4, port);

  print('Server running on port $port');

  await for (HttpRequest request in server) {
    request.response
      ..write('Hello from Dart Cloud Function')
      ..close();
  }
}`;

// Runtime state
const runtimeVersions = ref([]);
const selectedRuntime = ref("");
const runtimeLoading = ref(false);
const errorMessage = ref("");
const saveMessage = ref("");

// Provider state (for redeploy flow)
const selectedProvider = ref(localStorage.getItem("selectedProvider") || "")
const providerOptions = ref([])

// Initial code
const initialCode = builder.code || localStorage.getItem("uploadedFunctionContent") || defaultCode;

// CodeMirror
const {
  editorContainer,
  uploadedFileName,
  code,
  focusEditor,
  getCode,
  setCode,
} = useCodeMirror(initialCode);

watch(
  code,
  (newCode) => {
    builder.code = newCode;
    localStorage.setItem("uploadedFunctionContent", newCode);
  },
);

onMounted(async () => {
  fetchRuntimeVersions();

  const providers = await fetchConnectedProviders()
  providerOptions.value = providers

  if (selectedProvider.value && !providers.includes(selectedProvider.value)) {
    selectedProvider.value = ""
    localStorage.removeItem("selectedProvider")
  }

  if (providers.length === 1) {
    selectedProvider.value = providers[0]
    localStorage.setItem("selectedProvider", providers[0])
  }

  const savedName = localStorage.getItem("uploadedFunctionName");
  if (savedName) uploadedFileName.value = savedName;
});


// Runtime selection
const handleRuntimeChange = (event) => {
  selectedRuntime.value = event.target.value;

  builder.runtime = selectedRuntime.value;
  localStorage.setItem("runtimeVersion", selectedRuntime.value);
};


// File upload
const handleFileUpload = async (event) => {
  const file = event.target.files[0];
  if (!file) return;

  const text = await file.text();
  setCode(text);
  uploadedFileName.value = file.name;
  builder.code = text;

  localStorage.setItem("uploadedFunctionContent", text);
  localStorage.setItem("uploadedFunctionName", file.name);
};


// Save button (optional now, but still useful)
const saveFunction = async () => {
  try {
    errorMessage.value = "";
    saveMessage.value = "";

    const currentCode = getCode();
    const fileName = uploadedFileName.value || "function.dart";

    if (!currentCode.trim()) {
      errorMessage.value = "Function code is required.";
      return;
    }

    builder.code = currentCode;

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

    const base = useApiV1BaseUrl();
    const idToken = localStorage.getItem("idToken");

    const provider = selectedProvider.value || localStorage.getItem("selectedProvider")
    //
    if (!provider) {
      errorMessage.value = "Please select a provider first."
      return
    }

    formData.append("provider", provider)

    await axios.post(`${base}/functions/upload/code`, formData, {
      headers: { Authorization: `Bearer ${idToken}` },
    })

    saveMessage.value = `Function "${fileName}" saved.`;

  } catch (err) {
    console.error("Upload error:", err.response?.data || err.message);
    errorMessage.value = err.response?.data?.error?.message || "Failed to save function code.";
  }
};


const fetchConnectedProviders = async () => {
  try {
    const base = useApiV1BaseUrl()
    const idToken = localStorage.getItem("idToken")
    const project = JSON.parse(localStorage.getItem("project_created") || "null")

    const res = await axios.get(
      `${base}/projects/${project.id}/integrations`,
      {
        headers: { Authorization: `Bearer ${idToken}` }
      }
    )

    const providers = (res.data?.integrations || [])
      .filter(i => i.status === "connected")
      .map(i => i.provider.toLowerCase())

    return filterAllowedProviders(providers)
  } catch (err) {
    console.error("Provider fetch error:", err)
    return []
  }
}

// Fetch runtimes
const fetchRuntimeVersions = async () => {
  runtimeLoading.value = true;

  try {
    const base = useApiV1BaseUrl();
    const idToken = localStorage.getItem("idToken");

    const res = await axios.get(`${base}/runtime-versions`, {
      headers: { Authorization: `Bearer ${idToken}` },
    });

    const data = res.data;

    runtimeVersions.value = data.supported || [];
    const defaultRuntime =
      data.default || data.latest || runtimeVersions.value[0]?.version || "";
    const storedRuntime = normalizeStoredRuntimeVersion(
      localStorage.getItem("runtimeVersion") || "",
      defaultRuntime
    );
    selectedRuntime.value = builder.runtime || storedRuntime || defaultRuntime;
    builder.runtime = selectedRuntime.value;
    if (selectedRuntime.value) {
      localStorage.setItem("runtimeVersion", selectedRuntime.value);
    }

  } catch (err) {
    console.error("Runtime fetch error:", err.response?.data || err.message);
    errorMessage.value = "Could not load runtime versions. You can still continue with the default runtime.";
  } finally {
    runtimeLoading.value = false;
  }
};


// Navigation
const emit = defineEmits(["goBack", "goToEntFuncDesc"]);

const goBack = () => emit("goBack");

const goToEntFuncDesc = async () => {
  const currentCode = getCode().trim();

  if (!currentCode) {
    errorMessage.value = "Please add function code before continuing.";
    return;
  }

  builder.code = currentCode;
  localStorage.setItem("uploadedFunctionContent", currentCode);
  if (!uploadedFileName.value) {
    uploadedFileName.value = "main.dart";
    localStorage.setItem("uploadedFunctionName", uploadedFileName.value);
  }

  const providers = await fetchConnectedProviders()
  providerOptions.value = providers

  if (!providers.length) {
    errorMessage.value = "No connected provider found."
    return
  }

  if (providers.length > 1 && !selectedProvider.value) {
    errorMessage.value = "Please select a provider before continuing."
    return
  }

  // persist provider
  if (providers.length === 1) {
    selectedProvider.value = providers[0]
  }

  localStorage.setItem("selectedProvider", selectedProvider.value)

  emit("goToEntFuncDesc");
};

watch(selectedProvider, (val) => {
  if (val) {
    localStorage.setItem("selectedProvider", val)
  }
})
</script>

<template>
  <div>
    <div class="grid grid-cols-1 gap-8">
      <h1 class="text-3xl font-bold">Add Function Code</h1>
      <p class="text-gray-400 pt-2">
        Write or upload the Dart entry point that will run in your container.
      </p>

      <div class="flex flex-wrap gap-3 pt-6">
        <div class="bg-[#42489E] border border-blue-700 text-white rounded-lg px-6 py-3 font-semibold">
          Details
        </div>
        <div class="bg-blue-100 border border-blue-400 rounded-lg px-6 py-3 font-semibold">
          Code
        </div>
        <div class="border border-gray-300 rounded-lg px-6 py-3 text-gray-500">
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

    <div class="py-10 grid grid-cols-1 md:grid-cols-[280px_minmax(0,1fr)] gap-8">
      <div class="flex flex-col space-y-4">
        <button @click="focusEditor"
          class="px-4 py-2 border border-gray-300 font-semibold rounded-lg hover:bg-gray-200">
          Focus Editor
        </button>

        <button @click="$refs.fileInput.click()"
          class="px-4 py-2 border border-gray-300 font-semibold rounded-lg hover:bg-gray-200">
          Upload Code
        </button>
        <input type="file" ref="fileInput" @change="handleFileUpload" accept=".dart,.txt" class="hidden" />

        <div class="mb-4">
          <label class="block text-sm font-semibold text-gray-700 mb-2">
            Select Cloud Provider
          </label>

          <select v-model="selectedProvider" class="w-full px-4 py-2 border rounded-lg">
            <option disabled value="">Select provider</option>
            <option v-for="provider in providerOptions" :key="provider" :value="provider">
              {{ providerLabel(provider) }}
            </option>
          </select>
        </div>

        <!-- Runtime Selection -->
        <div class="mb-6">
          <label class="block text-sm font-semibold text-gray-700 mb-2">
            Select Dart Runtime Version
          </label>

          <select v-model="selectedRuntime" @change="handleRuntimeChange"
            class="w-full px-4 py-2 border rounded-lg bg-white focus:outline-none focus:ring-2 focus:ring-[#42489E]">
            <option disabled value="">
              {{ runtimeLoading ? "Loading runtimes..." : "Select runtime" }}
            </option>

            <option v-for="runtime in runtimeVersions" :key="runtime.id" :value="runtime.id">
              {{ runtime.id }}
              <span v-if="runtime.id === selectedRuntime"> (default)</span>
            </option>
          </select>
        </div>
      </div>


      <!-- Right Column - CodeMirror -->
      <div class="flex flex-col">
        <h2 class="text-xl font-semibold text-gray-700 mb-2">Function Code</h2>

        <div v-if="uploadedFileName" class="text-sm text-gray-500 mb-2">
          Editing: {{ uploadedFileName }}
        </div>


        <!-- Editor mounts here -->
        <div ref="editorContainer" class="border rounded-lg h-80 resize-y overflow-auto"></div>

        <div class="flex justify-end mt-2">
          <button @click="saveFunction"
            class="px-4 py-2 hover:bg-gray-200 border border-gray-200 font-semibold rounded-lg">
            Save Function
          </button>
        </div>
        <p v-if="saveMessage" class="text-sm text-green-600 mt-2">{{ saveMessage }}</p>
      </div>
    </div>

    <p v-if="errorMessage" class="text-sm text-red-600 mb-4">{{ errorMessage }}</p>

    <div class="flex pt-2 col-span-2 space-x-2">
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
