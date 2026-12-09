<script setup>
import { computed, ref } from 'vue'
import { useAwsOidcIntegration } from '~/composables/useAwsOidcIntegration'

const props = defineProps({
  projectId: {
    type: String,
    default: '',
  },
  title: {
    type: String,
    default: 'AWS OIDC Setup',
  },
  providerLabel: {
    type: String,
    default: 'AWS',
  },
})

const emit = defineEmits(['verified', 'cancel'])

const currentStep = ref(1)
const showManualSteps = ref(false)

const {
  canVerify,
  copyMessage,
  copyValue,
  errorMessage,
  fetchSetupCommands,
  hasSetupCommands,
  region,
  roleArn,
  setupCommands,
  setupLoading,
  successMessage,
  verifyConnection,
  verifyLoading,
} = useAwsOidcIntegration({
  projectId: computed(() => props.projectId),
})

const steps = computed(() => {
  return [
    { id: 1, label: 'Fetch Commands' },
    { id: 2, label: 'Run CLI Setup' },
    { id: 3, label: 'Verify Role' },
    { id: 4, label: 'Connected' },
  ]
})

const setupSteps = computed(() => setupCommands.value?.steps || [])
const setupWarnings = computed(() => setupCommands.value?.warnings || [])
const cloudFormation = computed(() => setupCommands.value?.cloudFormation || null)
const finalStep = computed(() => setupCommands.value?.finalStep || null)
const shouldShowManualSteps = computed(() => {
  return !cloudFormation.value || showManualSteps.value
})

const fetchAndAdvance = async () => {
  const result = await fetchSetupCommands()
  if (result) {
    currentStep.value = 2
  }
}

const goToVerifyStep = () => {
  if (hasSetupCommands.value) {
    currentStep.value = 3
  }
}

const handleVerify = async () => {
  const result = await verifyConnection()
  if (result) {
    currentStep.value = 4
    emit('verified', result)
  }
}

const handleBack = () => {
  if (currentStep.value === 1) {
    emit('cancel')
    return
  }

  if (currentStep.value === 4) {
    emit('cancel')
    return
  }

  currentStep.value -= 1
}

const downloadCloudFormation = () => {
  const artifact = cloudFormation.value
  if (!artifact?.content || !artifact?.filename) {
    return
  }

  const blob = new Blob([artifact.content], { type: 'text/yaml;charset=utf-8' })
  const url = URL.createObjectURL(blob)
  const link = document.createElement('a')
  link.href = url
  link.download = artifact.filename
  link.click()
  URL.revokeObjectURL(url)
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
          Use AWS CLI to configure OIDC federation, then verify the trust with DCF.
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

    <div class="grid grid-cols-2 md:grid-cols-4 gap-3" data-testid="aws-oidc-steps">
      <div
        v-for="step in steps"
        :key="step.id"
        class="rounded-lg border px-3 py-2 text-sm"
        :class="currentStep >= step.id ? 'border-[#42389E] text-[#42389E] bg-[#42389E]/5' : 'border-gray-200 text-gray-500'"
      >
        {{ step.id }}. {{ step.label }}
      </div>
    </div>

    <div v-if="errorMessage" class="rounded-lg border border-rose-200 bg-rose-50 px-4 py-3 text-sm text-rose-700">
      {{ errorMessage }}
    </div>

    <div v-if="successMessage" class="rounded-lg border border-emerald-200 bg-emerald-50 px-4 py-3 text-sm text-emerald-700">
      {{ successMessage }}
    </div>

    <div v-if="copyMessage" class="rounded-lg border border-sky-200 bg-sky-50 px-4 py-3 text-sm text-sky-700">
      {{ copyMessage }}
    </div>

    <div v-if="currentStep === 1" class="space-y-4" data-testid="aws-oidc-fetch-step">
      <div class="rounded-lg border border-gray-200 bg-gray-50 p-4 text-sm text-gray-700">
        DCF will fetch the exact CLI script from the backend. You will run the commands locally in your AWS CLI session.
      </div>

      <button
        type="button"
        class="inline-flex items-center rounded-md bg-[#42389E] px-4 py-2 text-white hover:opacity-90 disabled:opacity-50"
        :disabled="setupLoading"
        @click="fetchAndAdvance"
      >
        {{ setupLoading ? 'Fetching...' : 'Fetch CLI Commands' }}
      </button>
    </div>

    <div v-else-if="currentStep === 2" class="space-y-4" data-testid="aws-oidc-commands-step">
      <div class="rounded-lg border border-amber-200 bg-amber-50 p-4 text-sm text-amber-800">
        Use the recommended CloudFormation setup in your AWS account, then return here to verify the role trust.
      </div>

      <div
        v-for="item in setupWarnings"
        :key="item"
        class="rounded-lg border border-amber-200 bg-amber-50 px-4 py-3 text-sm text-amber-800"
      >
        {{ item }}
      </div>

      <div
        v-if="cloudFormation"
        class="rounded-xl border border-[#42389E]/30 bg-[#42389E]/5 p-4 space-y-4"
        data-testid="aws-cloudformation-artifact"
      >
        <div>
          <div class="text-sm font-semibold text-gray-900">
            Recommended: CloudFormation setup
          </div>
          <p class="mt-1 text-sm text-gray-600">
            Download or copy the generated template, deploy it in AWS, then use the stack outputs during verification.
          </p>
        </div>

        <div v-if="cloudFormation.notes?.length" class="rounded-lg border border-sky-200 bg-sky-50 p-3 text-sm text-sky-800">
          <ul class="list-disc space-y-1 pl-5">
            <li v-for="note in cloudFormation.notes" :key="note">
              {{ note }}
            </li>
          </ul>
        </div>

        <div class="grid gap-3 md:grid-cols-3">
          <button
            type="button"
            class="rounded-md bg-[#42389E] px-4 py-2 text-sm text-white hover:opacity-90"
            @click="downloadCloudFormation"
          >
            Download template
          </button>
          <button
            type="button"
            class="rounded-md border border-[#42389E]/40 px-4 py-2 text-sm text-[#42389E] hover:bg-white"
            @click="copyValue(cloudFormation.content)"
          >
            Copy template
          </button>
          <button
            type="button"
            class="rounded-md border border-[#42389E]/40 px-4 py-2 text-sm text-[#42389E] hover:bg-white"
            @click="copyValue(cloudFormation.deployCommand)"
          >
            Copy deploy command
          </button>
        </div>

        <div v-if="cloudFormation.deployCommand" class="rounded-lg bg-gray-950 p-3 text-xs text-gray-100">
          <div class="mb-2 text-[11px] font-semibold uppercase tracking-wide text-gray-400">
            Deploy command
          </div>
          <pre class="whitespace-pre-wrap break-all font-mono">{{ cloudFormation.deployCommand }}</pre>
        </div>

        <div v-if="cloudFormation.outputsRequiredByDcf?.length" class="text-sm text-gray-600">
          Required stack outputs:
          <span class="font-mono text-xs text-gray-800">
            {{ cloudFormation.outputsRequiredByDcf.join(', ') }}
          </span>
        </div>
      </div>

      <div v-if="cloudFormation" class="flex justify-end">
        <button
          type="button"
          class="text-sm font-medium text-[#42389E] hover:underline"
          @click="showManualSteps = !showManualSteps"
        >
          {{ showManualSteps ? 'Hide manual steps' : 'Show advanced manual steps' }}
        </button>
      </div>

      <template v-if="shouldShowManualSteps">
        <div
          v-for="step in setupSteps"
          :key="step.step"
          class="rounded-xl border border-gray-200 p-4 space-y-3"
        >
        <div>
          <div class="text-sm font-semibold text-gray-900">
            Step {{ step.step }}. {{ step.title }}
          </div>
          <p class="mt-1 text-sm text-gray-600">
            {{ step.description }}
          </p>
        </div>

        <div v-if="step.commands?.length" class="space-y-3">
          <div
            v-for="command in step.commands"
            :key="command"
            class="rounded-lg bg-gray-950 p-3 text-xs text-gray-100"
          >
            <div class="flex items-start justify-between gap-3">
              <pre class="whitespace-pre-wrap break-all font-mono">{{ command }}</pre>
              <button
                type="button"
                class="shrink-0 rounded border border-white/20 px-2 py-1 text-[11px] text-white hover:bg-white/10"
                @click="copyValue(command)"
              >
                Copy
              </button>
            </div>
          </div>
        </div>

        <div v-if="step.content" class="space-y-2">
          <div class="text-xs font-semibold uppercase tracking-wide text-gray-500">
            {{ step.filename || 'Generated Content' }}
          </div>
          <div class="rounded-lg bg-gray-950 p-3 text-xs text-gray-100">
            <div class="flex items-start justify-between gap-3">
              <pre class="whitespace-pre-wrap break-all font-mono">{{ step.content }}</pre>
              <button
                type="button"
                class="shrink-0 rounded border border-white/20 px-2 py-1 text-[11px] text-white hover:bg-white/10"
                @click="copyValue(step.content)"
              >
                Copy
              </button>
            </div>
          </div>
        </div>

        <div v-if="step.verify" class="rounded-lg border border-sky-200 bg-sky-50 p-3 text-sm text-sky-800">
          <div class="font-medium">
            Verify command
          </div>
          <div class="mt-2 flex items-start justify-between gap-3 rounded bg-white p-3 text-xs text-gray-700">
            <pre class="whitespace-pre-wrap break-all font-mono">{{ step.verify }}</pre>
            <button
              type="button"
              class="shrink-0 rounded border border-sky-200 px-2 py-1 text-[11px] text-sky-700 hover:bg-sky-100"
              @click="copyValue(step.verify)"
            >
              Copy
            </button>
          </div>
          <p v-if="step.verifyExpect" class="mt-2 text-xs">
            {{ step.verifyExpect }}
          </p>
        </div>

        <p v-if="step.saveOutput" class="text-sm text-gray-600">
          {{ step.saveOutput }}
        </p>

        <p v-if="step.note" class="text-sm text-gray-600">
          {{ step.note }}
        </p>
        </div>
      </template>

      <div v-if="finalStep" class="rounded-xl border border-[#42389E]/30 bg-[#42389E]/5 p-4 text-sm text-gray-700">
        <div class="font-semibold text-gray-900">
          {{ finalStep.title }}
        </div>
        <p class="mt-1">
          {{ finalStep.description }}
        </p>
        <div v-if="finalStep.roleArnFormat" class="mt-2 rounded bg-white p-3 font-mono text-xs text-gray-700">
          {{ finalStep.roleArnFormat }}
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

    <div v-else-if="currentStep === 3" class="space-y-4" data-testid="aws-oidc-verify-step">
      <div class="rounded-lg border border-gray-200 bg-gray-50 p-4 text-sm text-gray-700">
        Enter the IAM role ARN you created in AWS and the AWS region you want DCF to use.
      </div>

      <div class="space-y-3">
        <div>
          <label class="mb-1 block text-sm font-medium text-gray-700">
            Role ARN
          </label>
          <input
            v-model="roleArn"
            type="text"
            placeholder="arn:aws:iam::123456789012:role/dcf-gke-role"
            class="w-full rounded-md border border-gray-300 px-3 py-2 focus:border-[#42389E] focus:outline-none focus:ring-2 focus:ring-[#42389E]/20"
            data-testid="aws-role-arn"
          />
        </div>

        <div>
          <label class="mb-1 block text-sm font-medium text-gray-700">
            Region
          </label>
          <input
            v-model="region"
            type="text"
            placeholder="us-east-1"
            class="w-full rounded-md border border-gray-300 px-3 py-2 focus:border-[#42389E] focus:outline-none focus:ring-2 focus:ring-[#42389E]/20"
            data-testid="aws-region"
          />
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
          class="rounded-md bg-[#42389E] px-4 py-2 text-white hover:opacity-90 disabled:opacity-50"
          :disabled="!canVerify"
          @click="handleVerify"
        >
          {{ verifyLoading ? 'Verifying...' : 'Verify Connection' }}
        </button>
      </div>
    </div>

    <div v-else class="space-y-4" data-testid="aws-oidc-success-step">
      <div class="rounded-lg border border-emerald-200 bg-emerald-50 p-4 text-sm text-emerald-700">
        {{ providerLabel }} integration is connected and will now be reflected from the backend integration state.
      </div>

      <div class="flex items-center justify-between gap-3">
        <button
          type="button"
          class="rounded-md border border-gray-300 px-4 py-2 text-gray-700 hover:bg-gray-50"
          @click="emit('cancel')"
        >
          Back to Integrations
        </button>
      </div>
    </div>
  </div>
</template>
