<script setup>
import { computed } from 'vue'

// 🧠 Props and Emits
const props = defineProps({
  plan: { type: String, required: true }
})
const emit = defineEmits(['get-started'])

// ⚙️ Dynamic Feature List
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

// ▶️ Event Emitter
const handleClick = () => emit('get-started')
</script>

<template>
  <section class="flex items-center justify-center min-h-screen bg-gray-100">
    <article class="bg-white w-160 rounded-lg shadow-lg p-6 space-y-6">

      <!-- 🟣 Logo -->
      <div class="flex justify-center">
        <img src="/icons/DCFColored.svg" alt="DCF Logo" class="w-48 h-16" />
      </div>

      <!-- 🎉 Title -->
      <header class="text-center space-y-2">
        <h2 class="text-xl font-bold">
          🎉 Welcome To <span class="text-[#42489E]">Dartcloud Function!</span> 🎉
        </h2>
        <p class="text-gray-500 text-sm">
          You've unlocked the ultimate toolkit! 🚀 Here's what you can do now:
        </p>
      </header>

      <!-- 🧩 Feature List -->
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

      <!-- 🚀 Get Started Button -->
      <footer>
        <button
          @click="handleClick"
          class="w-full py-2 rounded bg-[#42489E] hover:bg-[#4338ca] text-white font-medium transition hover:opacity-90"
        >
          Get Started
        </button>
      </footer>
    </article>
  </section>
</template>
