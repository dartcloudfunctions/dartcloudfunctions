<template>
  <div class="flex h-screen w-screen overflow-hidden relative">
    <!-- 🩵 Left Content -->
    <section class="w-1/2 p-6 space-y-6">
      <!-- ✅ Plan Header -->
      <div>
        <h1 v-if="isEnterpriseRoute" class="text-2xl font-semibold">Your current plan is Enterprise</h1>
        <h1 v-if="isStandardRoute" class="text-2xl font-semibold">Your current plan is Standard</h1>
        <h1 v-if="isSandboxRoute" class="text-2xl font-semibold">Your current plan is Sandbox</h1>
        <h1 v-if="isEnhancedRoute" class="text-2xl font-semibold">Your current plan is Enhanced</h1>

        <p v-if="isEnterpriseRoute" class="text-gray-500 pt-2">See what you can do using this plan.</p>
        <p class="text-gray-500 pt-2">Upgrade to Access</p>
      </div>

      <!-- 🌟 Feature List -->
      <div class="grid grid-cols-2 gap-4">
        <div
          v-for="(feature, index) in features"
          :key="index"
          class="flex items-center gap-2"
        >
          <img src="/icons/green_checkmark.svg" alt="Checkmark" class="w-5 h-5" />
          <span>{{ feature }}</span>
        </div>
      </div>

      <!-- 📨 Info Card -->
      <div class="bg-blue-100 border border-blue-200 rounded-lg p-4">
        <p>If you want to cancel your membership, make sure to contact us.</p>
      </div>

      <!-- 💳 Plan Cards -->
      <div class="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-4 p-4">
        <!-- 🧪 Sandbox -->
        <div
          class="relative flex flex-col border rounded-sm p-4 w-full max-w-xs"
          :class="isSandboxRoute ? 'border-blue-500 bg-blue-50' : 'border-gray-200'"
        >
          <h3 class="text-lg font-semibold flex items-center gap-2">
            Sandbox
            <img v-if="isSandboxRoute" src="/icons/check-circle.png" alt="Selected" class="w-4 h-4" />
          </h3>

          <div class="flex flex-cols-2 py-2">
            <p class="text-2xl text-black pr-2">FREE</p>
            <p class="text-sm text-gray-300 pt-2">7 days only</p>
          </div>

          <button
            @click="selectPlan('sandbox')"
            class="mt-auto w-full py-1 px-3 rounded text-black"
            :class="isSandboxRoute ? 'bg-gray-300 text-gray-800 cursor-default' : 'bg-gray-300 hover:bg-gray-400'"
            :disabled="isSandboxRoute"
          >
            {{ isSandboxRoute ? 'Current Plan' : 'Select' }}
          </button>
        </div>

        <!-- 💼 Standard -->
        <div
          class="relative flex flex-col border rounded-sm p-4"
          :class="isStandardRoute ? 'border-blue-500 bg-blue-50' : 'border-gray-200'"
        >
          <h3 class="text-lg font-semibold flex items-center gap-2">
            Standard
            <img v-if="isStandardRoute" src="/icons/check-circle.png" alt="Selected" class="w-4 h-4" />
          </h3>

          <div class="flex flex-cols-2 py-2">
            <p class="text-2xl text-black pr-2">$24</p>
            <p class="text-sm text-gray-300 pt-2">/year</p>
          </div>

          <button
            @click="selectPlan('standard')"
            class="mt-auto w-full py-1 px-3 rounded text-black"
            :class="isStandardRoute ? 'bg-[#42489E] text-white cursor-default' : 'bg-gray-300 hover:bg-gray-400'"
            :disabled="isStandardRoute"
          >
            {{ isStandardRoute ? 'Current Plan' : 'Upgrade Plan' }}
          </button>
        </div>

        <!-- 🚀 Enhanced -->
        <div
          class="relative flex flex-col border rounded-sm p-4 w-full max-w-xs"
          :class="isEnhancedRoute ? 'border-blue-500 bg-blue-50' : 'border-gray-200'"
        >
          <h3 class="text-lg font-semibold flex items-center gap-2">
            Enhanced
            <img v-if="isEnhancedRoute" src="/icons/check-circle.png" alt="Selected" class="w-4 h-4" />
          </h3>

          <div class="flex flex-cols-2 py-2">
            <p class="text-2xl text-black pr-2">$288</p>
            <p class="text-sm text-gray-300 pt-2">/year</p>
          </div>

          <button
            @click="selectPlan('enhanced')"
            class="mt-auto w-full py-1 px-3 rounded text-black"
            :class="isEnhancedRoute ? 'bg-[#42489E] text-white cursor-default' : 'bg-gray-300 hover:bg-gray-400'"
            :disabled="isEnhancedRoute"
          >
            {{ isEnhancedRoute ? 'Current Plan' : 'Upgrade Plan' }}
          </button>
        </div>

        <!-- 🏢 Enterprise -->
        <div
          class="relative flex flex-col border rounded-sm p-4 w-full max-w-xs"
          :class="isEnterpriseRoute ? 'border-blue-500 bg-blue-50' : 'border-gray-200'"
        >
          <h3 class="text-lg font-semibold flex items-center gap-2">
            Enterprise
            <img v-if="isEnterpriseRoute" src="/icons/check-circle.png" alt="Selected" class="w-4 h-4" />
          </h3>

          <p class="text-sm text-gray-400 py-2">
            Unlock the full potential of our services with the Enterprise Membership
          </p>

          <button
            @click="selectPlan('enterprise')"
            class="mt-auto w-full py-1 px-3 rounded text-black"
            :class="isEnterpriseRoute ? 'bg-[#42489E] text-gray-800 cursor-default' : 'bg-[#E5E5E5] hover:bg-gray-400'"
            :disabled="isEnterpriseRoute"
          >
            {{ isEnterpriseRoute ? 'Current Plan' : 'Upgrade Plan' }}
          </button>
        </div>
      </div>
    </section>

    <!-- 🔹 Divider -->
    <div class="w-px bg-gray-300 h-full"></div>

    <!-- 🧭 Right Info Section -->
    <aside class="w-1/4 flex flex-col p-6 overflow-y-auto relative">
      <div
        v-if="showCard"
        class="bg-[#42489E] border border-gray-200 rounded-xl shadow-md p-2 w-full max-w-sm"
      >
        <img src="/images/contact-img.png" alt="Support" class="rounded-md w-full" />
        <img src="/icons/DCFlogo.png" alt="Logo" class="h-4 mt-4" />

        <h2 class="text-lg text-white font-semibold mt-2">Submit a Support Ticket</h2>

        <p class="text-sm text-gray-300 my-6">
          Get help from our team if you’re experiencing issues or have questions.
        </p>

        <div class="flex justify-center">
          <button class="bg-[#42489E] w-3/4 hover:bg-[#52489F] text-black font-medium py-2 rounded">
            Contact Us
          </button>
        </div>
      </div>
    </aside>

    <!-- 📞 Floating Contact Button -->
    <div class="fixed top-1/2 right-0 -translate-y-1/2 z-50">
      <button
        @click="showCard = !showCard"
        class="bg-gray-700 text-white px-2 py-2 rounded-l-md text-xs"
        style="writing-mode: vertical-rl;"
      >
        <p class="-rotate-180">Contact</p>
      </button>
    </div>
  </div>
</template>

<script setup>
import { ref, computed } from 'vue'
import { useRoute } from 'vue-router'

const route = useRoute()
const showCard = ref(false)

const currentPlan = computed(() => route.name || 'sandbox')

const isSandboxRoute = computed(() => currentPlan.value === 'sandbox')
const isStandardRoute = computed(() => currentPlan.value === 'standard')
const isEnhancedRoute = computed(() => currentPlan.value === 'enhanced')
const isEnterpriseRoute = computed(() => currentPlan.value === 'enterprise')

const features = computed(() => {
  if (isEnterpriseRoute.value) {
    return [
      'Custom user and team terms',
      'Contract-led compliance planning',
      'Premium integrations by agreement',
      'Enterprise GKE runtime target',
      'GCP, AWS, and Azure deployment targets'
    ]
  }

  if (isEnhancedRoute.value) {
    return [
      'Unlimited projects',
      'Unlimited functions',
      'Deployment and status summaries',
      'Managed Dart deployments',
      'GCP, AWS, and Azure targets'
    ]
  }

  if (isStandardRoute.value) {
    return [
      'Unlimited projects',
      'Unlimited functions',
      'Managed Dart deployments',
      'GCP deployment target',
      'Deployment logs'
    ]
  }

  return [
    'Temporary storage',
    'Temporary testing environment',
    'Limited function executions',
    '7 day access'
  ]
})

function selectPlan(plan) {
  if (currentPlan.value !== plan) {
    console.log(`Plan selected: ${plan} – Stripe checkout would start here.`)
  }
}
</script>
