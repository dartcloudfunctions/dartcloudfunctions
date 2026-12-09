<script setup lang="ts">
import { isRecoverableSuiteRead, suiteFailureMessage, suiteUuid } from '~/utils/suiteWorkspace'
const { $suiteFunctions: suite } = useNuxtApp()
const route = useRoute()
const organization = typeof route.query.organization === 'string' ? route.query.organization : ''
const valid = suiteUuid.test(organization)
const busy = ref(false), error = ref(''), retryRead = ref(false)
definePageMeta({ layout: false })
useHead({ title: 'Open DartCloudFunctions · Aortem Suite', meta: [{ name: 'robots', content: 'noindex' }] })
async function open(signIn = false) {
  if (!valid || !suite.configured || busy.value) return
  busy.value = true; error.value = ''; retryRead.value = false
  try {
    if (signIn) await suite.signIn(); else await suite.load()
    await navigateTo({ path: '/StandardPage', query: { organization } })
  } catch (failure) {
    error.value = suiteFailureMessage(failure)
    retryRead.value = isRecoverableSuiteRead(failure)
  }
  finally { busy.value = false }
}
onMounted(async () => {
  if (valid && suite.configured) { suite.begin(organization); await open() }
})
</script>
<template>
  <main class="flex min-h-screen items-center justify-center bg-gray-50 px-5 py-10">
    <section class="w-full max-w-xl rounded-2xl border border-gray-200 bg-white p-8">
      <img src="/icons/DCFColored.svg" alt="DartCloudFunctions" class="h-12 max-w-60 object-contain" />
      <p class="mt-8 text-sm font-semibold text-[#42389E]">Aortem Suite · Standard</p>
      <h1 class="mt-3 text-3xl font-bold text-gray-900">Open your functions</h1>
      <p class="mt-4 text-gray-600">Use your Aortem account to open this application's DartCloudFunctions workspace.</p>
      <p v-if="!valid" role="alert" class="mt-6 text-gray-700">Open DartCloudFunctions from your organization in the Aortem console.</p>
      <p v-else-if="!suite.configured" role="alert" class="mt-6 text-gray-700">We could not open Suite access. Return to your Aortem console or contact customer support.</p>
      <template v-else>
        <p v-if="error" role="alert" class="mt-6 rounded-lg bg-red-50 p-4 text-red-800">{{ error }}</p>
        <button v-if="retryRead" type="button" :disabled="busy" class="mt-6 rounded-lg bg-[#42389E] px-5 py-3 font-semibold text-white disabled:opacity-60" @click="open()">{{ busy ? 'Opening your workspace…' : 'Retry opening workspace' }}</button>
        <button v-else type="button" :disabled="busy" class="mt-6 rounded-lg bg-[#42389E] px-5 py-3 font-semibold text-white disabled:opacity-60" @click="open(true)">{{ busy ? 'Opening your workspace…' : 'Continue with your Aortem Google account' }}</button>
      </template>
      <nav aria-label="Help" class="mt-8 flex flex-wrap gap-5 text-sm text-[#42389E] underline">
        <a href="https://console.aortem.io/">Aortem console</a>
        <a href="https://app.aortem.io/support">Customer support</a>
      </nav>
    </section>
  </main>
</template>
