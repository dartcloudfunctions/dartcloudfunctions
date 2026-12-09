<template>
  <div class="mt-4 bg-white p-4 rounded-[8px] shadow">
    <div class="flex flex-wrap items-center justify-between gap-3 mb-4">
      <div>
        <h2 class="text-lg font-medium">DartCloudFunctions Flags</h2>
        <p class="text-sm text-gray-500">
          Manage the IntelliToggle flags consumed by the DCF backend.
        </p>
      </div>

      <div class="flex flex-wrap items-center gap-2">
        <select
          v-model="environment"
          class="border border-gray-300 rounded-[8px] px-3 py-2 text-sm"
          @change="fetchFlags"
        >
          <option value="development">development</option>
          <option value="production">production</option>
        </select>

        <button
          class="px-3 py-2 border border-gray-300 rounded-[8px] text-sm hover:bg-gray-100"
          :disabled="loading"
          @click="fetchFlags"
        >
          Refresh
        </button>

        <button
          class="bg-[#42489E] text-white px-4 py-2 rounded-[8px] text-sm disabled:opacity-50"
          :disabled="saving || loading"
          @click="bootstrapFlags"
        >
          Create Missing Flags
        </button>
      </div>
    </div>

    <div v-if="error" class="mb-4 rounded-[8px] bg-red-50 text-red-700 px-4 py-3 text-sm">
      {{ error }}
    </div>

    <div v-if="loading" class="py-8 text-center text-gray-500">
      Loading feature flags...
    </div>

    <div v-else class="overflow-x-auto">
      <table class="min-w-full text-sm">
        <thead>
          <tr class="text-left text-gray-500 border-b">
            <th class="py-3 pr-4">Flag</th>
            <th class="py-3 pr-4">Type</th>
            <th class="py-3 pr-4">Default Value</th>
            <th class="py-3 pr-4">Enabled</th>
            <th class="py-3 pr-4">Status</th>
            <th class="py-3 pr-4 text-right">Actions</th>
          </tr>
        </thead>
        <tbody>
          <tr
            v-for="flag in flags"
            :key="flag.key"
            class="border-b last:border-b-0 align-top"
          >
            <td class="py-4 pr-4 min-w-[280px]">
              <div class="font-medium text-gray-900">{{ flag.name }}</div>
              <div class="font-mono text-xs text-gray-500 mt-1">{{ flag.key }}</div>
              <div class="text-xs text-gray-500 mt-2 max-w-[360px]">
                {{ flag.description }}
              </div>
            </td>
            <td class="py-4 pr-4">
              <span class="rounded bg-gray-100 px-2 py-1 text-xs">{{ flag.type }}</span>
            </td>
            <td class="py-4 pr-4 min-w-[220px]">
              <select
                v-if="flag.type === 'boolean'"
                v-model="drafts[flag.key].defaultValue"
                class="w-full border border-gray-300 rounded-[8px] px-3 py-2"
              >
                <option value="true">true</option>
                <option value="false">false</option>
              </select>
              <input
                v-else
                v-model="drafts[flag.key].defaultValue"
                class="w-full border border-gray-300 rounded-[8px] px-3 py-2"
              />
            </td>
            <td class="py-4 pr-4">
              <button
                class="relative inline-flex h-6 w-11 items-center rounded-full transition-colors"
                :class="drafts[flag.key].enabled ? 'bg-green-500' : 'bg-gray-300'"
                @click="drafts[flag.key].enabled = !drafts[flag.key].enabled"
              >
                <span
                  class="inline-block h-5 w-5 rounded-full bg-white shadow transition-transform"
                  :class="drafts[flag.key].enabled ? 'translate-x-5' : 'translate-x-1'"
                />
              </button>
            </td>
            <td class="py-4 pr-4">
              <span
                class="rounded px-2 py-1 text-xs"
                :class="flag.configured ? 'bg-green-50 text-green-700' : 'bg-amber-50 text-amber-700'"
              >
                {{ flag.configured ? 'Configured' : 'Missing' }}
              </span>
              <div v-if="flag.updatedAt" class="text-xs text-gray-400 mt-2">
                Updated {{ formatDate(flag.updatedAt) }}
              </div>
            </td>
            <td class="py-4 pr-4 text-right whitespace-nowrap">
              <button
                class="px-3 py-2 border border-gray-300 rounded-[8px] mr-2 hover:bg-gray-100"
                :disabled="saving || !flag.configured"
                @click="evaluateFlag(flag)"
              >
                Test
              </button>
              <button
                class="px-3 py-2 bg-[#42489E] text-white rounded-[8px] disabled:opacity-50"
                :disabled="saving || !flag.configured"
                @click="saveFlag(flag)"
              >
                Save
              </button>
            </td>
          </tr>
        </tbody>
      </table>
    </div>

    <div v-if="evaluationResult" class="mt-4 rounded-[8px] border border-gray-200 p-4">
      <div class="flex items-center justify-between mb-2">
        <h3 class="font-medium">Evaluation Result</h3>
        <button class="text-sm text-gray-500" @click="evaluationResult = null">Close</button>
      </div>
      <pre class="text-xs overflow-auto bg-[#F8F8F8] p-3 rounded-[8px]">{{ evaluationResult }}</pre>
    </div>
  </div>
</template>

<script setup>
import adminApi from '@/services/adminApi'

const environment = ref('production')
const flags = ref([])
const drafts = ref({})
const loading = ref(false)
const saving = ref(false)
const error = ref('')
const evaluationResult = ref(null)

const flagUrl = (path = '') =>
  `/api/v1/admin/feature-flags${path}?environment=${encodeURIComponent(environment.value)}`

const formatDraftValue = (flag) => {
  const value = flag.currentValue
  if (flag.type === 'boolean') {
    return String(value === true || value === 'true')
  }
  return String(value)
}

const hydrateDrafts = () => {
  drafts.value = Object.fromEntries(
    flags.value.map((flag) => [
      flag.key,
      {
        defaultValue: formatDraftValue(flag),
        enabled: flag.enabled === true,
      },
    ]),
  )
}

const parseValue = (flag, rawValue) => {
  if (flag.type === 'boolean') {
    return rawValue === true || rawValue === 'true'
  }
  if (flag.type === 'number') {
    const parsed = Number(rawValue)
    if (Number.isNaN(parsed)) {
      throw new Error(`${flag.key} must be a number.`)
    }
    return parsed
  }
  return rawValue
}

const fetchFlags = async () => {
  loading.value = true
  error.value = ''
  evaluationResult.value = null
  try {
    const response = await adminApi.get(flagUrl())
    flags.value = response.data?.data || []
    hydrateDrafts()
  } catch (err) {
    error.value =
      err?.response?.data?.message || err?.message || 'Failed to load feature flags.'
  } finally {
    loading.value = false
  }
}

const bootstrapFlags = async () => {
  saving.value = true
  error.value = ''
  try {
    await adminApi.post(flagUrl('/bootstrap'))
    await fetchFlags()
  } catch (err) {
    error.value =
      err?.response?.data?.message || err?.message || 'Failed to create missing flags.'
  } finally {
    saving.value = false
  }
}

const saveFlag = async (flag) => {
  saving.value = true
  error.value = ''
  try {
    const draft = drafts.value[flag.key]
    await adminApi.patch(
      flagUrl(`/${encodeURIComponent(flag.key)}`),
      {
        defaultValue: parseValue(flag, draft.defaultValue),
        enabled: draft.enabled,
      },
    )
    await fetchFlags()
  } catch (err) {
    error.value =
      err?.response?.data?.message || err?.message || 'Failed to save feature flag.'
  } finally {
    saving.value = false
  }
}

const evaluateFlag = async (flag) => {
  saving.value = true
  error.value = ''
  try {
    const response = await adminApi.post(
      flagUrl(`/${encodeURIComponent(flag.key)}/evaluate`),
      {
        targetingKey: 'admin-smoke-test',
        tenantId: 'admin-smoke-test',
        plan: 'standard',
        attributes: {
          source: 'dcf-admin-dashboard',
          environment: environment.value,
        },
      },
    )
    evaluationResult.value = JSON.stringify(response.data?.data || response.data, null, 2)
  } catch (err) {
    error.value =
      err?.response?.data?.message || err?.message || 'Failed to evaluate feature flag.'
  } finally {
    saving.value = false
  }
}

const formatDate = (value) => {
  const date = new Date(value)
  return Number.isNaN(date.getTime()) ? value : date.toLocaleString()
}

onMounted(fetchFlags)
</script>
