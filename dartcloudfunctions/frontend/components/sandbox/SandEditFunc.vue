<script setup>
import { ref, onMounted } from 'vue'
import { useNuxtApp } from 'nuxt/app'
import { useCodeMirror } from '~/composables/useCodeMirror'

const props = defineProps({ functionId: { type: String, required: true } })
const emit = defineEmits(['close'])
const { $api } = useNuxtApp()
const { editorContainer, getCode, setCode } = useCodeMirror('')
const currentFunction = ref(null)
const loading = ref(false)
const saving = ref(false)
const errorMessage = ref('')
const savedMessage = ref('')
const saveUnconfirmed = ref(false)
const runtime = ref('')

const codeOf = fn => fn?.code_file ?? fn?.codeFile ?? ''
const projectOf = fn => fn?.project_id ?? fn?.projectId ?? ''
const tenantOf = fn => fn?.tenant_id ?? fn?.tenantId ?? ''
const unwrap = response => response?.data?.data ?? response?.data ?? response

async function loadFunction() {
  if (loading.value || saving.value) return
  loading.value = true
  errorMessage.value = ''
  savedMessage.value = ''
  currentFunction.value = null
  try {
    // This existing endpoint derives the tenant from verified server claims.
    // A parent row or a client-supplied project cannot authorize this view.
    const payload = unwrap(await $api('/functions/tenant/all', { method: 'GET' }))
    const fn = Array.isArray(payload) ? payload.find(item => item.id === props.functionId) : null
    if (!fn || !projectOf(fn) || !tenantOf(fn)) {
      errorMessage.value = 'This function is unavailable in your current workspace.'
      setCode('')
      return
    }
    currentFunction.value = fn
    runtime.value = fn.runtime || 'Not specified'
    setCode(codeOf(fn))
    saveUnconfirmed.value = false
  } catch (_) {
    errorMessage.value = 'Unable to load the saved function. Reload to try again.'
    setCode('')
  } finally {
    loading.value = false
  }
}

async function saveFunction() {
  if (loading.value || saving.value || !currentFunction.value || saveUnconfirmed.value) return
  const before = currentFunction.value
  const source = getCode()
  if (!source.trim()) {
    errorMessage.value = 'Function code is required.'
    return
  }
  saving.value = true
  errorMessage.value = ''
  savedMessage.value = ''
  try {
    // Only content and the selected ID are sent. Tenant, project, deployment
    // status and endpoint remain server-owned. No deployment is requested.
    const saved = unwrap(await $api('/functions/update', {
      method: 'PUT', body: { id: props.functionId, code_file: source },
    }))
    if (saved?.id !== props.functionId || projectOf(saved) !== projectOf(before) ||
        tenantOf(saved) !== tenantOf(before) || codeOf(saved) !== source) {
      throw new Error('Save receipt does not match selected content')
    }
    currentFunction.value = saved
    savedMessage.value = 'Function code saved. Deployment is unchanged.'
  } catch (_) {
    saveUnconfirmed.value = true
    errorMessage.value = 'Save was not confirmed. Reload the function to check its saved content before saving again.'
  } finally {
    saving.value = false
  }
}
onMounted(loadFunction)
</script>

<template>
  <div class="p-6">
    <h1 class="text-2xl font-semibold mb-4">{{ currentFunction?.name || 'Function' }}</h1>
    <p v-if="loading" role="status">Loading saved function...</p>
    <p v-if="errorMessage" role="alert" class="mb-4 text-red-600">{{ errorMessage }}</p>
    <p v-if="savedMessage" role="status" class="mb-4 text-green-700">{{ savedMessage }}</p>
    <div class="flex gap-6">
      <div class="flex-1 bg-gray-100 p-4 rounded-lg overflow-auto">
        <div ref="editorContainer" aria-label="Dart function source" class="min-h-80" />
      </div>
      <div class="w-1/3 flex flex-col space-y-4">
        <h2 class="font-semibold">Function Configuration</h2>
        <p>Runtime: {{ runtime }}</p>
        <p v-if="currentFunction">{{ currentFunction.description }}</p>
        <p class="text-sm text-gray-600">Saving updates the function source. It does not deploy or invoke it.</p>
        <div class="flex flex-wrap gap-2 mt-6">
          <button type="button" class="bg-gray-500 text-white px-4 py-2 rounded-lg" :disabled="saving" @click="emit('close')">Close</button>
          <button type="button" class="bg-gray-200 px-4 py-2 rounded-lg" :disabled="saving || loading" @click="loadFunction">Reload saved function</button>
          <button type="button" class="bg-blue-600 text-white px-4 py-2 rounded-lg disabled:opacity-50" :disabled="saving || loading || !currentFunction || saveUnconfirmed" @click="saveFunction">{{ saving ? 'Saving...' : 'Save' }}</button>
        </div>
      </div>
    </div>
  </div>
</template>
