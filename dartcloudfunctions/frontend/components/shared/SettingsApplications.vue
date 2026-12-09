<script setup>
import { computed, onMounted, ref } from 'vue'
import { useApiBaseUrl } from '~/composables/useApiBaseUrl'
import {
  fetchCurrentTenantSummary,
  getStoredOrganizationName,
  getTenantRequestHeaders,
} from '~/composables/useTenantOrganization'

const API_BASE_URL = useApiBaseUrl()

const availableScopes = [
  { value: 'projects:read', label: 'Projects read' },
  { value: 'projects:write', label: 'Projects write' },
  { value: 'functions:read', label: 'Functions read' },
  { value: 'functions:write', label: 'Functions write' },
  { value: 'deployments:read', label: 'Deployments read' },
  { value: 'deployments:write', label: 'Deployments write' },
  { value: 'integrations:read', label: 'Integrations read' },
  { value: 'integrations:write', label: 'Integrations write' },
  { value: 'uploads:write', label: 'Uploads write' },
]

const clients = ref([])
const projects = ref([])
const loading = ref(false)
const saving = ref(false)
const errorMessage = ref('')
const successMessage = ref('')
const searchQuery = ref('')
const showInactive = ref(false)
const isCreateModalOpen = ref(false)
const createdClient = ref(null)

const form = ref({
  name: '',
  projectId: '',
  environment: 'development',
  scopes: ['projects:read', 'functions:read'],
  expiresAt: '',
})

const activeClients = computed(() =>
  clients.value.filter(client => client.status === 'active'),
)

const inactiveClients = computed(() =>
  clients.value.filter(client => client.status !== 'active'),
)

const filteredClients = computed(() => {
  const query = searchQuery.value.trim().toLowerCase()
  return clients.value
    .filter(client => showInactive.value || client.status === 'active')
    .filter(client => {
      if (!query) return true
      return [
        client.name,
        client.clientId,
        client.projectId,
        client.environment,
        client.status,
        ...(client.scopes || []),
      ]
        .filter(Boolean)
        .join(' ')
        .toLowerCase()
        .includes(query)
    })
})

const getIdToken = () => globalThis.localStorage?.getItem('idToken')?.trim()

const requestHeaders = () => {
  const idToken = getIdToken()
  if (!idToken) {
    throw new Error('Authorization missing. Please log in again.')
  }
  return getTenantRequestHeaders(idToken)
}

const readJson = async response => {
  const payload = await response.json().catch(() => null)
  if (!response.ok) {
    throw new Error(
      payload?.message ||
        payload?.error_description ||
        payload?.error ||
        `Request failed with ${response.status}`,
    )
  }
  return payload
}

const loadClients = async () => {
  loading.value = true
  errorMessage.value = ''
  try {
    const response = await fetch(`${API_BASE_URL}/api/v1/oauth2/clients`, {
      headers: requestHeaders(),
    })
    const payload = await readJson(response)
    clients.value = Array.isArray(payload?.clients) ? payload.clients : []
  } catch (error) {
    errorMessage.value = error.message || 'Unable to load OAuth2 clients.'
  } finally {
    loading.value = false
  }
}

const loadProjects = async () => {
  try {
    const tenant = await fetchCurrentTenantSummary().catch(() => null)
    const organizationName =
      tenant?.name?.toString().trim() ||
      tenant?.organization_name?.toString().trim() ||
      getStoredOrganizationName()

    if (!organizationName) return

    const response = await fetch(
      `${API_BASE_URL}/api/v1/projects-list/${encodeURIComponent(
        organizationName,
      )}`,
      {
        headers: requestHeaders(),
      },
    )
    const payload = await readJson(response)
    projects.value = Array.isArray(payload?.data) ? payload.data : []

    const storedProject = JSON.parse(
      globalThis.localStorage?.getItem('project_created') || 'null',
    )
    const preferredProjectId = storedProject?.id?.toString() || ''
    if (preferredProjectId && !form.value.projectId) {
      form.value.projectId = preferredProjectId
    }
  } catch (error) {
    console.warn('Unable to hydrate project list for OAuth2 clients:', error)
  }
}

onMounted(async () => {
  await Promise.all([loadClients(), loadProjects()])
})

const resetForm = () => {
  form.value = {
    name: '',
    projectId: projects.value[0]?.id?.toString() || '',
    environment: 'development',
    scopes: ['projects:read', 'functions:read'],
    expiresAt: '',
  }
}

const openCreateModal = () => {
  errorMessage.value = ''
  successMessage.value = ''
  createdClient.value = null
  resetForm()
  isCreateModalOpen.value = true
}

const closeCreateModal = () => {
  isCreateModalOpen.value = false
  saving.value = false
}

const closeCredentials = () => {
  createdClient.value = null
}

const createClient = async () => {
  errorMessage.value = ''
  successMessage.value = ''

  if (!form.value.name.trim()) {
    errorMessage.value = 'Client name is required.'
    return
  }
  if (!form.value.projectId.trim()) {
    errorMessage.value = 'Project is required.'
    return
  }
  if (!form.value.scopes.length) {
    errorMessage.value = 'Select at least one scope.'
    return
  }

  saving.value = true
  try {
    const response = await fetch(`${API_BASE_URL}/api/v1/oauth2/clients`, {
      method: 'POST',
      headers: requestHeaders(),
      body: JSON.stringify({
        name: form.value.name.trim(),
        projectId: form.value.projectId.trim(),
        environment: form.value.environment,
        scopes: form.value.scopes,
        expiresAt: form.value.expiresAt || null,
      }),
    })
    const client = await readJson(response)
    clients.value = [client, ...clients.value]
    createdClient.value = client
    isCreateModalOpen.value = false
    successMessage.value = 'OAuth2 client created.'
  } catch (error) {
    errorMessage.value = error.message || 'Unable to create OAuth2 client.'
  } finally {
    saving.value = false
  }
}

const toggleClient = async client => {
  const enabled = client.status !== 'active'
  errorMessage.value = ''
  successMessage.value = ''
  try {
    const response = await fetch(
      `${API_BASE_URL}/api/v1/oauth2/clients/${encodeURIComponent(
        client.clientId || client.id,
      )}/toggle`,
      {
        method: 'PATCH',
        headers: requestHeaders(),
        body: JSON.stringify({ enabled }),
      },
    )
    const updated = await readJson(response)
    replaceClient(updated)
    successMessage.value = enabled ? 'Client enabled.' : 'Client disabled.'
  } catch (error) {
    errorMessage.value = error.message || 'Unable to update OAuth2 client.'
  }
}

const revokeClient = async client => {
  errorMessage.value = ''
  successMessage.value = ''
  try {
    const response = await fetch(
      `${API_BASE_URL}/api/v1/oauth2/clients/${encodeURIComponent(
        client.clientId || client.id,
      )}`,
      {
        method: 'DELETE',
        headers: requestHeaders(),
      },
    )
    const updated = await readJson(response)
    replaceClient(updated)
    successMessage.value = 'Client revoked.'
  } catch (error) {
    errorMessage.value = error.message || 'Unable to revoke OAuth2 client.'
  }
}

const replaceClient = updated => {
  clients.value = clients.value.map(client =>
    (client.clientId || client.id) === (updated.clientId || updated.id)
      ? updated
      : client,
  )
}

const copyText = async value => {
  if (!value) return
  await navigator.clipboard?.writeText(value)
  successMessage.value = 'Copied.'
}

const formatDate = value => {
  if (!value) return 'Never'
  return new Intl.DateTimeFormat('en', {
    year: 'numeric',
    month: 'short',
    day: '2-digit',
  }).format(new Date(value))
}

const projectLabel = projectId => {
  const project = projects.value.find(item => item.id?.toString() === projectId)
  return project?.project_name || projectId || 'All projects'
}
</script>

<template>
  <div class="space-y-6">
    <div class="flex flex-wrap items-start justify-between gap-4">
      <div>
        <h3 class="text-xl font-semibold text-gray-900">Applications</h3>
        <p class="mt-1 text-sm text-gray-500">
          Manage OAuth2 client credentials for API access.
        </p>
      </div>

      <button
        type="button"
        class="inline-flex items-center rounded-md bg-[#42489E] px-4 py-2 text-sm font-semibold text-white shadow-sm hover:bg-[#363b85] disabled:cursor-not-allowed disabled:opacity-60"
        :disabled="loading"
        @click="openCreateModal"
      >
        Create OAuth2 Client
      </button>
    </div>

    <div class="grid grid-cols-1 gap-3 md:grid-cols-3">
      <div class="rounded-md border border-gray-200 px-4 py-3">
        <p class="text-xs font-medium uppercase text-gray-500">Active</p>
        <p class="mt-1 text-2xl font-semibold text-gray-900">
          {{ activeClients.length }}
        </p>
      </div>
      <div class="rounded-md border border-gray-200 px-4 py-3">
        <p class="text-xs font-medium uppercase text-gray-500">Inactive</p>
        <p class="mt-1 text-2xl font-semibold text-gray-900">
          {{ inactiveClients.length }}
        </p>
      </div>
      <div class="rounded-md border border-gray-200 px-4 py-3">
        <p class="text-xs font-medium uppercase text-gray-500">Scopes</p>
        <p class="mt-1 text-2xl font-semibold text-gray-900">
          {{ availableScopes.length }}
        </p>
      </div>
    </div>

    <div
      v-if="errorMessage"
      class="rounded-md border border-red-200 bg-red-50 px-4 py-3 text-sm text-red-700"
    >
      {{ errorMessage }}
    </div>
    <div
      v-if="successMessage"
      class="rounded-md border border-green-200 bg-green-50 px-4 py-3 text-sm text-green-700"
    >
      {{ successMessage }}
    </div>

    <div class="flex flex-wrap items-center justify-between gap-3">
      <input
        v-model="searchQuery"
        type="search"
        class="h-10 w-full rounded-md border border-gray-300 px-3 text-sm focus:border-[#42489E] focus:outline-none focus:ring-1 focus:ring-[#42489E] md:w-80"
        placeholder="Search clients"
      />
      <label class="flex items-center gap-2 text-sm text-gray-600">
        <input
          v-model="showInactive"
          type="checkbox"
          class="h-4 w-4 rounded border-gray-300 text-[#42489E] focus:ring-[#42489E]"
        />
        Show inactive
      </label>
    </div>

    <div class="overflow-hidden rounded-md border border-gray-200">
      <div v-if="loading" class="px-6 py-12 text-center text-sm text-gray-500">
        Loading OAuth2 clients...
      </div>
      <div
        v-else-if="!filteredClients.length"
        class="px-6 py-12 text-center text-sm text-gray-500"
      >
        No OAuth2 clients found.
      </div>
      <table v-else class="min-w-full divide-y divide-gray-200">
        <thead class="bg-gray-50">
          <tr>
            <th class="px-4 py-3 text-left text-xs font-semibold uppercase text-gray-500">
              Client
            </th>
            <th class="px-4 py-3 text-left text-xs font-semibold uppercase text-gray-500">
              Project
            </th>
            <th class="px-4 py-3 text-left text-xs font-semibold uppercase text-gray-500">
              Environment
            </th>
            <th class="px-4 py-3 text-left text-xs font-semibold uppercase text-gray-500">
              Scopes
            </th>
            <th class="px-4 py-3 text-left text-xs font-semibold uppercase text-gray-500">
              Status
            </th>
            <th class="px-4 py-3 text-right text-xs font-semibold uppercase text-gray-500">
              Actions
            </th>
          </tr>
        </thead>
        <tbody class="divide-y divide-gray-200 bg-white">
          <tr v-for="client in filteredClients" :key="client.clientId || client.id">
            <td class="px-4 py-4 align-top">
              <div class="text-sm font-medium text-gray-900">{{ client.name }}</div>
              <div class="mt-1 text-xs text-gray-500">
                {{ client.clientId || client.id }}
              </div>
              <div class="mt-1 text-xs text-gray-500">
                Created {{ formatDate(client.createdAt) }}
              </div>
            </td>
            <td class="px-4 py-4 align-top text-sm text-gray-700">
              {{ projectLabel(client.projectId) }}
            </td>
            <td class="px-4 py-4 align-top text-sm capitalize text-gray-700">
              {{ client.environment }}
            </td>
            <td class="px-4 py-4 align-top">
              <div class="flex max-w-sm flex-wrap gap-1">
                <span
                  v-for="scope in client.scopes"
                  :key="scope"
                  class="rounded bg-gray-100 px-2 py-1 text-xs font-medium text-gray-700"
                >
                  {{ scope }}
                </span>
              </div>
            </td>
            <td class="px-4 py-4 align-top">
              <span
                class="rounded px-2 py-1 text-xs font-semibold"
                :class="
                  client.status === 'active'
                    ? 'bg-green-100 text-green-700'
                    : 'bg-gray-100 text-gray-600'
                "
              >
                {{ client.status }}
              </span>
              <div class="mt-2 text-xs text-gray-500">
                Expires {{ formatDate(client.expiresAt) }}
              </div>
            </td>
            <td class="px-4 py-4 text-right align-top">
              <div class="flex justify-end gap-2">
                <button
                  type="button"
                  class="rounded-md border border-gray-300 px-3 py-1.5 text-xs font-medium text-gray-700 hover:bg-gray-50"
                  :disabled="client.status === 'revoked'"
                  @click="toggleClient(client)"
                >
                  {{ client.status === 'active' ? 'Disable' : 'Enable' }}
                </button>
                <button
                  type="button"
                  class="rounded-md border border-red-200 px-3 py-1.5 text-xs font-medium text-red-700 hover:bg-red-50 disabled:cursor-not-allowed disabled:opacity-50"
                  :disabled="client.status === 'revoked'"
                  @click="revokeClient(client)"
                >
                  Revoke
                </button>
              </div>
            </td>
          </tr>
        </tbody>
      </table>
    </div>

    <div
      v-if="isCreateModalOpen"
      class="fixed inset-0 z-[999] flex items-center justify-center bg-gray-900 bg-opacity-50 p-4"
      @click.self="closeCreateModal"
    >
      <div class="w-full max-w-2xl rounded-lg bg-white shadow-2xl">
        <div class="flex items-start justify-between border-b px-6 py-4">
          <div>
            <h4 class="text-lg font-semibold text-gray-900">
              Create OAuth2 Client
            </h4>
            <p class="mt-1 text-sm text-gray-500">
              The client secret is shown once after creation.
            </p>
          </div>
          <button
            type="button"
            class="rounded-md p-1 text-gray-500 hover:bg-gray-100"
            @click="closeCreateModal"
          >
            X
          </button>
        </div>

        <div class="space-y-5 px-6 py-5">
          <div>
            <label class="block text-sm font-medium text-gray-700">
              Client Name <span class="text-red-600">*</span>
            </label>
            <input
              v-model="form.name"
              type="text"
              class="mt-1 w-full rounded-md border border-gray-300 px-3 py-2 text-sm focus:border-[#42489E] focus:outline-none focus:ring-1 focus:ring-[#42489E]"
              placeholder="CI deployer"
            />
          </div>

          <div class="grid grid-cols-1 gap-4 md:grid-cols-2">
            <div>
              <label class="block text-sm font-medium text-gray-700">
                Project <span class="text-red-600">*</span>
              </label>
              <select
                v-if="projects.length"
                v-model="form.projectId"
                class="mt-1 w-full rounded-md border border-gray-300 px-3 py-2 text-sm focus:border-[#42489E] focus:outline-none focus:ring-1 focus:ring-[#42489E]"
              >
                <option value="" disabled>Select project</option>
                <option
                  v-for="project in projects"
                  :key="project.id"
                  :value="project.id"
                >
                  {{ project.project_name || project.id }}
                </option>
              </select>
              <input
                v-else
                v-model="form.projectId"
                type="text"
                class="mt-1 w-full rounded-md border border-gray-300 px-3 py-2 text-sm focus:border-[#42489E] focus:outline-none focus:ring-1 focus:ring-[#42489E]"
                placeholder="Project ID"
              />
            </div>

            <div>
              <label class="block text-sm font-medium text-gray-700">
                Integration Environment
              </label>
              <select
                v-model="form.environment"
                class="mt-1 w-full rounded-md border border-gray-300 px-3 py-2 text-sm focus:border-[#42489E] focus:outline-none focus:ring-1 focus:ring-[#42489E]"
              >
                <option value="development">Development</option>
                <option value="production">Production</option>
              </select>
            </div>
          </div>

          <div>
            <label class="block text-sm font-medium text-gray-700">
              Expiry Date
            </label>
            <input
              v-model="form.expiresAt"
              type="date"
              class="mt-1 w-full rounded-md border border-gray-300 px-3 py-2 text-sm focus:border-[#42489E] focus:outline-none focus:ring-1 focus:ring-[#42489E]"
            />
          </div>

          <fieldset>
            <legend class="text-sm font-medium text-gray-700">
              Scopes <span class="text-red-600">*</span>
            </legend>
            <div class="mt-2 grid grid-cols-1 gap-2 md:grid-cols-3">
              <label
                v-for="scope in availableScopes"
                :key="scope.value"
                class="flex items-center gap-2 rounded-md border border-gray-200 px-3 py-2 text-sm text-gray-700"
              >
                <input
                  v-model="form.scopes"
                  type="checkbox"
                  :value="scope.value"
                  class="h-4 w-4 rounded border-gray-300 text-[#42489E] focus:ring-[#42489E]"
                />
                {{ scope.label }}
              </label>
            </div>
          </fieldset>
        </div>

        <div class="flex justify-end gap-3 border-t bg-gray-50 px-6 py-4">
          <button
            type="button"
            class="rounded-md border border-gray-300 px-4 py-2 text-sm font-medium text-gray-700 hover:bg-white"
            @click="closeCreateModal"
          >
            Cancel
          </button>
          <button
            type="button"
            class="rounded-md bg-[#42489E] px-4 py-2 text-sm font-semibold text-white hover:bg-[#363b85] disabled:cursor-not-allowed disabled:opacity-60"
            :disabled="saving"
            @click="createClient"
          >
            {{ saving ? 'Creating...' : 'Create Client' }}
          </button>
        </div>
      </div>
    </div>

    <div
      v-if="createdClient"
      class="fixed inset-0 z-[999] flex items-center justify-center bg-gray-900 bg-opacity-50 p-4"
      @click.self="closeCredentials"
    >
      <div class="w-full max-w-lg rounded-lg bg-white shadow-2xl">
        <div class="border-b px-6 py-4">
          <h4 class="text-lg font-semibold text-gray-900">
            Client Credentials
          </h4>
          <p class="mt-1 text-sm text-gray-500">
            Save this client secret now. It will not be shown again.
          </p>
        </div>

        <div class="space-y-4 px-6 py-5">
          <div>
            <label class="block text-sm font-medium text-gray-700">
              Client ID
            </label>
            <div class="mt-1 flex rounded-md border border-gray-300">
              <input
                :value="createdClient.clientId"
                readonly
                class="min-w-0 flex-1 rounded-l-md px-3 py-2 text-sm text-gray-900 focus:outline-none"
              />
              <button
                type="button"
                class="border-l px-3 text-sm font-medium text-gray-700 hover:bg-gray-50"
                @click="copyText(createdClient.clientId)"
              >
                Copy
              </button>
            </div>
          </div>

          <div>
            <label class="block text-sm font-medium text-gray-700">
              Client Secret
            </label>
            <div class="mt-1 flex rounded-md border border-gray-300">
              <input
                :value="createdClient.clientSecret"
                readonly
                class="min-w-0 flex-1 rounded-l-md px-3 py-2 text-sm text-gray-900 focus:outline-none"
              />
              <button
                type="button"
                class="border-l px-3 text-sm font-medium text-gray-700 hover:bg-gray-50"
                @click="copyText(createdClient.clientSecret)"
              >
                Copy
              </button>
            </div>
          </div>
        </div>

        <div class="border-t bg-gray-50 px-6 py-4">
          <button
            type="button"
            class="w-full rounded-md bg-[#42489E] px-4 py-2 text-sm font-semibold text-white hover:bg-[#363b85]"
            @click="closeCredentials"
          >
            Continue
          </button>
        </div>
      </div>
    </div>
  </div>
</template>
