<script setup lang="ts">
import { isRecoverableSuiteRead, suiteFailureMessage, suiteUuid } from '~/utils/suiteWorkspace'
const { $suiteFunctions: suite } = useNuxtApp()
const route = useRoute()
const organization = typeof route.query.organization === 'string' ? route.query.organization : ''
const valid = suiteUuid.test(organization)
const context = computed(() => suite.context.value)
const writable = computed(() => context.value && context.value.role !== 'viewer')
const busy = ref(false), error = ref(''), notice = ref('')
const listLoaded = ref(false), retryRead = ref<(() => Promise<void>) | null>(null)
const rows = ref<Array<{id:string;name:string;status:string}>>([])
const nextCursor = ref<string | null>(null), selected = ref<string | null>(null)
const confirmingDelete = ref(false)
const empty = () => ({ name: '', description: '', code_file: '', pubspec_yaml: '', docker_file: '', runtime: 'dart' })
const draft = reactive(empty())
const savedDraft = ref(JSON.stringify(empty()))
const dirty = computed(() => JSON.stringify(draft) !== savedDraft.value)
function discardAllowed() { return !dirty.value || window.confirm('Discard your unsaved changes?') }
watch(context, value => {
  if (!value) { rows.value = []; listLoaded.value = false; retryRead.value = null; nextCursor.value = null; selected.value = null; Object.assign(draft, empty()); savedDraft.value = JSON.stringify(draft); confirmingDelete.value = false }
})
const fields = [
  { key: 'code_file' as const, label: 'Function source', max: 524288, rows: 12 },
  { key: 'pubspec_yaml' as const, label: 'pubspec.yaml', max: 65536, rows: 6 },
  { key: 'docker_file' as const, label: 'Dockerfile', max: 65536, rows: 6 },
]
useHead({ title: 'Functions | DartCloudFunctions', meta: [{ name: 'robots', content: 'noindex' }] })
async function perform(action: () => Promise<void>, recoverRead = false) {
  if (busy.value) return
  busy.value = true; error.value = ''; notice.value = ''; retryRead.value = null
  try { await action() } catch (failure) {
    error.value = suiteFailureMessage(failure)
    if (recoverRead && isRecoverableSuiteRead(failure)) retryRead.value = action
  }
  finally { busy.value = false }
}
async function list(more = false) {
  const cursor = more && nextCursor.value ? `?after=${encodeURIComponent(nextCursor.value)}` : ''
  const result = await suite.request<{functions:typeof rows.value;nextCursor:string|null}>(`/functions${cursor}`)
  rows.value = more ? [...rows.value, ...result.functions] : result.functions
  nextCursor.value = result.nextCursor
  listLoaded.value = true
}
async function enter(signIn = false) {
  await perform(async () => { if (signIn) await suite.signIn(); else if (!context.value) await suite.load(); await list() }, !signIn)
}
function create() { selected.value = null; Object.assign(draft, empty()); savedDraft.value = JSON.stringify(draft); confirmingDelete.value = false; notice.value = ''; error.value = ''; retryRead.value = null }
function newDraft() { if (discardAllowed()) create() }
async function logout() {
  if (!discardAllowed()) return false
  await perform(() => suite.logout())
  return !context.value
}
defineExpose({ logout })
async function open(id: string) {
  await perform(async () => {
    if (!discardAllowed()) return
    const result = await suite.request<Record<string,string>>(`/functions/${encodeURIComponent(id)}`)
    selected.value = result.id
    Object.assign(draft, empty(), Object.fromEntries(Object.keys(empty()).map(key => [key, result[key] ?? ''])))
    savedDraft.value = JSON.stringify(draft)
    confirmingDelete.value = false
  }, true)
}
async function save() {
  if (!writable.value || !listLoaded.value || !draft.name.trim()) return
  await perform(async () => {
    const result = await suite.request<{id:string}>(selected.value ? `/functions/${selected.value}` : '/functions', selected.value ? 'PUT' : 'POST', {...draft})
    selected.value = result.id
    savedDraft.value = JSON.stringify(draft)
    notice.value = 'Draft saved.'
    await refreshAfterWrite()
  })
}
async function remove() {
  if (!writable.value || !selected.value || !confirmingDelete.value) return
  await perform(async () => { await suite.request(`/functions/${selected.value}`, 'DELETE'); create(); notice.value = 'Draft deleted.'; await refreshAfterWrite() })
}
async function refreshAfterWrite() {
  try { await list() }
  catch (failure) {
    if (isRecoverableSuiteRead(failure)) retryRead.value = () => list()
    throw failure
  }
}
onMounted(async () => {
  if (valid && suite.configured) {
    if (context.value?.organizationId !== organization) suite.begin(organization)
    if (context.value) await perform(() => list(), true); else await enter()
  }
})
</script>

<template>
  <main class="bg-gray-50 px-2 py-6 text-gray-900">
    <div class="mx-auto max-w-full">
      <p class="text-sm font-semibold text-indigo-700">Aortem suite · Standard</p>
      <h1 class="mt-2 text-3xl font-bold">Your functions</h1>
      <p class="mt-3 max-w-3xl text-gray-600">Prepare and save function drafts in your application. Development and production share 100 management operations per month and the suite's storage allowance. No automatic overage charges.</p>
      <p class="mt-3 text-sm text-gray-600">Saving a draft does not deploy it. Builds and execution require your connected cloud account and are billed by your cloud provider.</p>
      <p v-if="!valid" role="alert" class="mt-6">Open DartCloudFunctions from your organization in the Aortem console.</p>
      <p v-else-if="!suite.configured" role="alert" class="mt-6">We could not open Suite access. Return to your Aortem console or contact customer support.</p>
      <template v-else>
        <p v-if="error" role="alert" class="mt-5 rounded-lg border border-red-200 bg-red-50 p-4 text-red-800">{{ error }}</p>
        <button v-if="retryRead" type="button" :disabled="busy" class="mt-3 rounded-lg bg-indigo-700 px-5 py-3 font-semibold text-white disabled:opacity-60" @click="perform(retryRead, true)">Retry loading</button>
        <p v-if="notice" role="status" class="mt-5 rounded-lg bg-green-50 p-4 text-green-800">{{ notice }}</p>
        <button v-if="!context" type="button" :disabled="busy" class="mt-6 rounded-lg bg-indigo-700 px-5 py-3 font-semibold text-white disabled:opacity-60" @click="enter(true)">{{ busy ? 'Opening your workspace…' : 'Continue with your Aortem Google account' }}</button>
        <div v-else class="mt-8 grid gap-6 lg:grid-cols-[18rem_minmax(0,1fr)]">
          <section aria-labelledby="saved-heading" class="rounded-xl border border-gray-200 bg-white p-5">
            <h2 id="saved-heading" class="text-lg font-semibold">Saved drafts</h2>
            <div class="my-4 flex flex-wrap gap-4 text-sm text-indigo-700 underline">
              <button :disabled="busy" @click="perform(() => list(), true)">Refresh list</button>
              <button v-if="writable && listLoaded" :disabled="busy" @click="newDraft">New draft</button>
            </div>
            <p v-if="!listLoaded" class="text-sm text-gray-600">{{ busy ? 'Loading your saved drafts…' : 'Your saved drafts could not be loaded.' }}</p>
            <p v-else-if="!rows.length" class="text-sm text-gray-600">Your saved drafts will appear here.</p>
            <ul class="space-y-2"><li v-for="row in rows" :key="row.id"><button :disabled="busy" :aria-current="selected === row.id ? 'true' : undefined" class="w-full break-words rounded-lg border border-gray-200 p-3 text-left hover:bg-indigo-50" @click="open(row.id)">{{ row.name }}<span class="block text-xs text-gray-500">{{ row.status }}</span></button></li></ul>
            <button v-if="nextCursor" :disabled="busy" class="mt-4 text-sm text-indigo-700 underline" @click="perform(() => list(true), true)">Load more drafts</button>
          </section>
          <section v-if="listLoaded" aria-labelledby="draft-heading" class="min-w-0 rounded-xl border border-gray-200 bg-white p-5 sm:p-7">
            <h2 id="draft-heading" class="text-xl font-semibold">{{ selected ? 'Edit draft' : 'New function draft' }}</h2>
            <p v-if="!writable" class="mt-3 text-sm text-gray-600">You have view access. An organization owner or admin can edit functions.</p>
            <form class="mt-5 space-y-5" @submit.prevent="save">
              <fieldset :disabled="busy || !writable" class="space-y-5 disabled:opacity-70">
                <div><label for="function-name" class="block text-sm font-medium">Function name</label><input id="function-name" v-model="draft.name" required maxlength="128" class="mt-2 w-full rounded-lg border border-gray-300 p-3" /></div>
                <div><label for="function-description" class="block text-sm font-medium">Description</label><textarea id="function-description" v-model="draft.description" maxlength="4096" rows="2" class="mt-2 w-full rounded-lg border border-gray-300 p-3" /></div>
                <div v-for="field in fields" :key="field.key"><label :for="field.key" class="block text-sm font-medium">{{ field.label }}</label><textarea :id="field.key" v-model="draft[field.key]" :rows="field.rows" :maxlength="field.max" spellcheck="false" class="mt-2 w-full rounded-lg border border-gray-300 p-3 font-mono text-sm" /></div>
                <button v-if="writable" type="submit" class="rounded-lg bg-indigo-700 px-5 py-3 font-semibold text-white disabled:opacity-60">{{ busy ? 'Please wait…' : 'Save draft' }}</button>
              </fieldset>
            </form>
            <div v-if="selected && writable" class="mt-6 border-t border-gray-100 pt-5">
              <button v-if="!confirmingDelete" :disabled="busy" class="text-sm text-red-700 underline" @click="confirmingDelete = true">Delete draft</button>
              <div v-else role="group" aria-label="Confirm draft deletion" class="flex flex-wrap items-center gap-4 text-sm"><span>Delete this saved draft?</span><button :disabled="busy" class="text-red-700 underline" @click="remove">Confirm deletion</button><button :disabled="busy" class="underline" @click="confirmingDelete = false">Cancel</button></div>
            </div>
          </section>
        </div>
      </template>
    </div>
  </main>
</template>
