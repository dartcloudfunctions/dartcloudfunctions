<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { useGcpWifIntegration } from '~/composables/useGcpWifIntegration'

const props = defineProps({
  projectId: {
    type: String,
    default: '',
  },
  title: {
    type: String,
    default: 'GCP Workload Identity Setup',
  },
  providerLabel: {
    type: String,
    default: 'GCP',
  },
  initialGcpProjectId: {
    type: String,
    default: '',
  },
  initialServiceAccountEmail: {
    type: String,
    default: '',
  },
  pendingVerification: {
    type: Boolean,
    default: false,
  },
})

const emit = defineEmits(['verified', 'cancel'])

const currentStep = ref(props.pendingVerification ? 2 : 1)

watch(
  () => props.pendingVerification,
  (pending) => {
    if (pending && currentStep.value < 2) {
      currentStep.value = 2
    }
  },
  { immediate: true },
)

const {
  bindingContext,
  canConnect,
  canVerify,
  connectLoading,
  connectSetup,
  copyMessage,
  copyValue,
  errorMessage,
  gcpProjectId,
  remediation,
  serviceAccountEmail,
  setupCommand,
  successMessage,
  verifyConnection,
  verifyLoading,
} = useGcpWifIntegration({
  projectId: computed(() => props.projectId),
  initialGcpProjectId: computed(() => props.initialGcpProjectId),
  initialServiceAccountEmail: computed(() => props.initialServiceAccountEmail),
})

const steps = computed(() => {
  return [
    { id: 1, label: 'Save Setup' },
    { id: 2, label: 'Grant Access' },
    { id: 3, label: 'Verify' },
    { id: 4, label: 'Connected' },
  ]
})

const handleConnect = async () => {
  const result = await connectSetup()
  if (result) {
    currentStep.value = 2
  }
}

const goToVerifyStep = () => {
  currentStep.value = 3
}

const handleVerify = async () => {
  const result = await verifyConnection()
  if (result) {
    currentStep.value = 4
    emit('verified', result)
  }
}

const handleBack = () => {
  if (currentStep.value === 1 || currentStep.value === 4) {
    emit('cancel')
    return
  }

  currentStep.value -= 1
}
</script>

<template>
  <div class="bg-white border border-gray-200 rounded-xl p-6 space-y-5">
    <div class="flex items-start justify-between gap-4">
      <div>
        <h3 class="text-xl font-semibold text-gray-900">
          {{ title }}
        </h3>
        <p class="text-sm text-gray-600 mt-1">
          Save the GCP service account details, run the IAM binding command in your GCP project, then verify the connection from DCF.
        </p>
      </div>

      <button
        type="button"
        class="text-sm text-gray-500 hover:text-gray-700"
        @click="emit('cancel')"
      >
        Close
      </button>
    </div>

    <div class="grid grid-cols-2 md:grid-cols-4 gap-3" data-testid="gcp-wif-steps">
      <div
        v-for="step in steps"
        :key="step.id"
        class="rounded-lg border px-3 py-2 text-sm"
        :class="
          currentStep >= step.id
            ? 'border-[#42389E] text-[#42389E] bg-[#42389E]/5'
            : 'border-gray-200 text-gray-500'
        "
      >
        {{ step.id }}. {{ step.label }}
      </div>
    </div>

    <div
      v-if="errorMessage"
      class="rounded-lg border border-rose-200 bg-rose-50 px-4 py-3 text-sm text-rose-700"
    >
      {{ errorMessage }}
    </div>

    <div
      v-if="remediation"
      class="rounded-lg border border-amber-200 bg-amber-50 px-4 py-4 text-sm text-amber-900"
    >
      <div class="font-semibold">
        {{ remediation.title }}
      </div>
      <div class="mt-2">
        {{ remediation.message }}
      </div>
      <div
        v-if="remediation.missingPermission"
        class="mt-3 font-mono text-xs text-amber-800"
      >
        {{ remediation.missingPermission }}
      </div>

      <div
        v-if="remediation.command"
        class="mt-3 rounded-lg bg-gray-950 p-3 text-xs text-gray-100"
      >
        <div class="flex items-start justify-between gap-3">
          <pre class="whitespace-pre-wrap break-all font-mono">{{ remediation.command }}</pre>
          <button
            type="button"
            class="rounded-md border border-white/20 px-3 py-1 text-xs text-white hover:bg-white/10"
            @click="copyValue(remediation.command)"
          >
            Copy
          </button>
        </div>
      </div>
    </div>

    <div
      v-if="successMessage"
      class="rounded-lg border border-emerald-200 bg-emerald-50 px-4 py-3 text-sm text-emerald-700"
    >
      {{ successMessage }}
    </div>

    <div
      v-if="copyMessage"
      class="rounded-lg border border-sky-200 bg-sky-50 px-4 py-3 text-sm text-sky-700"
    >
      {{ copyMessage }}
    </div>

    <div
      v-if="currentStep === 1"
      class="space-y-4"
      data-testid="gcp-wif-connect-step"
    >
      <div class="rounded-lg border border-gray-200 bg-gray-50 p-4 text-sm text-gray-700">
        DCF will save the onboarding state first. That keeps the backend and verify request aligned to the same GCP setup attempt.
      </div>

      <div class="space-y-3">
        <input
          v-model="gcpProjectId"
          data-testid="gcp-project-id"
          placeholder="GCP Project ID"
          class="w-full rounded-md border border-gray-300 px-3 py-2 focus:ring-2 focus:ring-[#42389E]"
        />

        <input
          v-model="serviceAccountEmail"
          data-testid="gcp-service-account"
          placeholder="Service Account Email"
          class="w-full rounded-md border border-gray-300 px-3 py-2 focus:ring-2 focus:ring-[#42389E]"
        />
      </div>

      <div class="flex items-center justify-between gap-3">
        <button
          type="button"
          class="rounded-md border border-gray-300 px-4 py-2 text-gray-700 hover:bg-gray-50"
          @click="handleBack"
        >
          Back
        </button>

        <button
          type="button"
          class="rounded-md bg-[#42389E] px-4 py-2 text-white hover:opacity-90 disabled:opacity-50"
          :disabled="!canConnect"
          @click="handleConnect"
        >
          {{ connectLoading ? 'Saving...' : 'Save Setup' }}
        </button>
      </div>
    </div>

    <div
      v-else-if="currentStep === 2"
      class="space-y-4"
      data-testid="gcp-wif-command-step"
    >
      <div class="rounded-lg border border-amber-200 bg-amber-50 p-4 text-sm text-amber-800">
        Run this command in your GCP project before continuing. It grants the DCF runtime service account permission to mint short-lived access tokens for your GCP service account.
      </div>

      <div
        v-if="pendingVerification"
        class="rounded-lg border border-sky-200 bg-sky-50 p-4 text-sm text-sky-800"
      >
        Setup can be resumed after refresh. DCF will reuse the pending GCP integration details already saved for this project.
      </div>

      <div class="grid gap-3 md:grid-cols-2 text-sm text-gray-700">
        <div class="rounded-lg border border-gray-200 p-4">
          <div class="text-xs font-semibold uppercase tracking-wide text-gray-500">
            GCP Project
          </div>
          <div class="mt-2 break-all font-mono">
            {{ gcpProjectId }}
          </div>
        </div>

        <div class="rounded-lg border border-gray-200 p-4">
          <div class="text-xs font-semibold uppercase tracking-wide text-gray-500">
            Service Account
          </div>
          <div class="mt-2 break-all font-mono">
            {{ serviceAccountEmail }}
          </div>
        </div>

        <div class="rounded-lg border border-gray-200 p-4">
          <div class="text-xs font-semibold uppercase tracking-wide text-gray-500">
            DCF Runtime Service Account
          </div>
          <div class="mt-2 break-all font-mono">
            {{ bindingContext.runtimeServiceAccountEmail }}
          </div>
        </div>

        <div class="rounded-lg border border-gray-200 p-4">
          <div class="text-xs font-semibold uppercase tracking-wide text-gray-500">
            DCF Runtime Project
          </div>
          <div class="mt-2 break-all font-mono text-xs">
            {{ bindingContext.runtimeProjectId }} ({{ bindingContext.environmentName }})
          </div>
        </div>
      </div>

      <div class="rounded-lg bg-gray-950 p-3 text-xs text-gray-100">
        <div class="flex items-start justify-between gap-3">
          <pre class="whitespace-pre-wrap break-all font-mono">{{ setupCommand }}</pre>
          <button
            type="button"
            class="rounded-md border border-white/20 px-3 py-1 text-xs text-white hover:bg-white/10"
            @click="copyValue(setupCommand)"
          >
            Copy
          </button>
        </div>
      </div>

      <div class="flex items-center justify-between gap-3">
        <button
          type="button"
          class="rounded-md border border-gray-300 px-4 py-2 text-gray-700 hover:bg-gray-50"
          @click="handleBack"
        >
          Back
        </button>

        <button
          type="button"
          class="rounded-md bg-[#42389E] px-4 py-2 text-white hover:opacity-90"
          @click="goToVerifyStep"
        >
          Continue to Verification
        </button>
      </div>
    </div>

    <div
      v-else-if="currentStep === 3"
      class="space-y-4"
      data-testid="gcp-wif-verify-step"
    >
      <div class="rounded-lg border border-gray-200 bg-gray-50 p-4 text-sm text-gray-700">
        After the IAM binding command succeeds, verify the connection so DCF can impersonate your service account and confirm project access.
      </div>

      <div class="space-y-3">
        <label class="block text-sm text-gray-700">
          <span class="mb-1 block font-medium">GCP Project ID</span>
          <input
            v-model="gcpProjectId"
            data-testid="gcp-verify-project-id"
            class="w-full rounded-md border border-gray-300 px-3 py-2 focus:ring-2 focus:ring-[#42389E]"
          />
        </label>

        <label class="block text-sm text-gray-700">
          <span class="mb-1 block font-medium">Service Account Email</span>
          <input
            v-model="serviceAccountEmail"
            data-testid="gcp-verify-service-account"
            class="w-full rounded-md border border-gray-300 px-3 py-2 focus:ring-2 focus:ring-[#42389E]"
          />
        </label>
      </div>

      <div class="flex items-center justify-between gap-3">
        <button
          type="button"
          class="rounded-md border border-gray-300 px-4 py-2 text-gray-700 hover:bg-gray-50"
          @click="handleBack"
        >
          Back
        </button>

        <button
          type="button"
          class="rounded-md bg-[#42389E] px-4 py-2 text-white hover:opacity-90 disabled:opacity-50"
          :disabled="!canVerify"
          @click="handleVerify"
        >
          {{ verifyLoading ? 'Verifying...' : 'Verify Connection' }}
        </button>
      </div>
    </div>

    <div
      v-else
      class="space-y-4"
      data-testid="gcp-wif-success-step"
    >
      <div class="rounded-lg border border-emerald-200 bg-emerald-50 p-4 text-sm text-emerald-700">
        {{ providerLabel }} integration is connected and will now be reflected from the backend integration state.
      </div>

      <div class="flex items-center justify-between gap-3">
        <button
          type="button"
          class="rounded-md border border-gray-300 px-4 py-2 text-gray-700 hover:bg-gray-50"
          @click="handleBack"
        >
          Back to Integrations
        </button>
      </div>
    </div>
  </div>
</template>
