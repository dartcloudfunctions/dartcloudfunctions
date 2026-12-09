<script setup>
import { computed, ref } from 'vue'
import { useRouter } from 'vue-router'
import { useSandboxApiBaseUrl } from '~/composables/useApiBaseUrl'

const props = defineProps({
  plan: { type: String, required: true }
})
const emit = defineEmits(['get-started', 'success', 'error'])

const router = useRouter()
const loading = ref(false)
const errorMsg = ref('')

const features = computed(() => {
  switch (props.plan) {
    case 'standard':
      return [
        'Unlimited Projects',
        'Unlimited Functions',
        'Managed Dart deployments',
        'GCP deployment target',
        'Plan upgrades supported',
        'Deployment logs'
      ]
    case 'enhanced':
    case 'enhance':
      return [
        'Deployment and status summaries',
        'Unlimited Projects',
        'Unlimited Functions',
        'Managed Dart deployments',
        'GCP, AWS, and Azure targets',
        'Plan upgrades supported',
        'Deployment logs'
      ]
    case 'sandbox':
      return [
        'Temporary storage',
        'Temporary testing environment',
        'Limited function executions'
      ]
    case 'enterprise':
      return [
        'Custom user and team terms',
        'Unlimited Functions',
        'Contract-led compliance planning',
        'Premium integrations by agreement',
        'Enterprise GKE runtime target',
        'GCP, AWS, and Azure deployment targets'
      ]
    default:
      return []
  }
})

async function subscribeToPlan() {
  loading.value = true
  errorMsg.value = ''

  try {
    if (props.plan !== 'sandbox') {
      emit('get-started')
      return
    }

    let idToken = localStorage.getItem('idToken') 
                  || localStorage.getItem('token')
                  || localStorage.getItem('authToken')
                  || sessionStorage.getItem('idToken')
    
    console.log('Token found:', !!idToken)

    if (!idToken) {
      throw new Error('Authentication required. Please sign in again.')
    }

    const response = await fetch(
      `${useSandboxApiBaseUrl()}/subscribe`,
      {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'Authorization': `Bearer ${idToken.trim()}`
        },
        body: JSON.stringify({
          idToken: idToken.trim()
        })
      }
    )

    console.log('Response status:', response.status)
    
    if (!response.ok) {
      let errorData
      try {
        errorData = await response.json()
      } catch {
        errorData = { message: `Request failed with status ${response.status}` }
      }
      
      console.error('Error data:', errorData)
      
      if (response.status === 401) {
        throw new Error('Session expired. Please sign in again.')
      }
      
      throw new Error(errorData.message || errorData.error || 'Subscription failed')
    }

    const data = await response.json()
    console.log('Success data:', data)

    emit('success', data)
    emit('get-started')

    //  Redirect to sandbox page
    router.push('/sandbox')

  } catch (err) {
    console.error('Subscription error:', err)
    errorMsg.value = err.message
    emit('error', err)
  } finally {
    loading.value = false
  }
}

function handleClick() {
  subscribeToPlan()
}
</script>

<template>
  <section class="flex items-center justify-center min-h-screen bg-gray-100">
    <article class="bg-white w-160 rounded-lg shadow-lg p-6 space-y-6">
      
      <!-- Error Message -->
      <div v-if="errorMsg" class="bg-red-100 border border-red-400 text-red-700 px-4 py-3 rounded relative">
        <strong class="font-bold">Error: </strong>
        <span class="block sm:inline">{{ errorMsg }}</span>
        <button 
          @click="errorMsg = ''" 
          class="absolute top-0 right-0 px-4 py-3"
        >
          <span class="text-2xl">&times;</span>
        </button>
      </div>

      <!-- Logo -->
      <div class="flex justify-center">
        <img src="/icons/DCFColored.svg" alt="DCF Logo" class="w-48 h-16" />
      </div>

      <!-- Title -->
      <header class="text-center space-y-2">
        <h2 class="text-xl font-bold">
          🎉 Welcome To <span class="text-[#42489E]">Dartcloud Function!</span> 🎉
        </h2>
        <p class="text-gray-500 text-sm">
          You've unlocked the ultimate toolkit! 🚀 Here's what you can do now:
        </p>
      </header>

      <!-- Feature List -->
      <section class="border border-gray-300 rounded-lg p-4">
        <h3 class="font-medium mb-2">Features:</h3>
        <ul class="space-y-2 text-gray-700">
          <li
            v-for="f in features"
            :key="f"
            class="flex items-center gap-2"
          >
            <span class="w-5 h-5 flex items-center justify-center bg-purple-100 text-purple-600 rounded-full">
              ✔
            </span>
            {{ f }}
          </li>
        </ul>
      </section>

      <!-- Get Started Button -->
      <footer>
        <button
          @click="handleClick"
          :disabled="loading"
          class="w-full py-2 rounded bg-[#42489E] hover:bg-[#4338ca] text-white font-medium transition hover:opacity-90 disabled:opacity-50 disabled:cursor-not-allowed"
        >
          <span v-if="loading">
            <svg class="animate-spin h-5 w-5 inline mr-2" xmlns="http://www.w3.org/2000/svg" fill="none" viewBox="0 0 24 24">
              <circle class="opacity-25" cx="12" cy="12" r="10" stroke="currentColor" stroke-width="4"></circle>
              <path class="opacity-75" fill="currentColor" d="M4 12a8 8 0 018-8V0C5.373 0 0 5.373 0 12h4zm2 5.291A7.962 7.962 0 014 12H0c0 3.042 1.135 5.824 3 7.938l3-2.647z"></path>
            </svg>
            Creating Sandbox...
          </span>
          <span v-else>Get Started</span>
        </button>
      </footer>
    </article>
  </section>
</template>
