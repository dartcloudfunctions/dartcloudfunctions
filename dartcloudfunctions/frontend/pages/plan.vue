<script setup>
defineOptions({ name: 'PlanPage' });

import { ref, onUnmounted } from 'vue';
import { useRouter } from 'vue-router';
import { onAuthStateChanged } from 'firebase/auth';
import { useNuxtApp } from 'nuxt/app';
import { toast } from 'vue3-toastify';

import bgImage from '/images/EnterpFormBG.png';
import WelcomeDCF from '../components/shared/welcomeDCF.vue';
import ProjectCreate from '../components/shared/projectCreate.vue';
import DCFNavbar from '../components/shared/DCFNavbar.vue';
import { useCheckout } from '~/composables/useCheckout';

const { $firebaseAuth, $api } = useNuxtApp();
const router = useRouter();
const { startCheckout: startBillingCheckout } = useCheckout();

const selectedPlan = ref(null);
const showEnterpriseForm = ref(false);
const enterpriseSubmitted = ref(false);
const showProjectCreate = ref(false);
const submittingEnterprise = ref(false);

const firstName = ref('');
const lastName = ref('');
const company = ref('');
const email = ref('');
const industry = ref('');
const companySize = ref('');
const message = ref('');
const useCase = ref('');
const timeline = ref('');
const jobTitle = ref('');
const featuresOfInterest = ref([]);
const currentTools = ref('');
const interestLevel = ref('');
const referralSource = ref('');

const enterpriseFeatureOptions = [
  'Managed Dart serverless deployments',
  'GCP, AWS, and Azure deployment targets',
  'Webhooks and scheduled jobs',
  'Enterprise GKE runtime',
  'Premium integrations',
  'Compliance planning',
];

const unsubscribeAuth = $firebaseAuth
  ? onAuthStateChanged($firebaseAuth, (user) => {
      if (!user) {
        router.replace('/login');
      }
    })
  : null;

onUnmounted(() => {
  if (typeof unsubscribeAuth === 'function') {
    unsubscribeAuth();
  }
});

const selectPlan = async (plan) => {
  if (plan === 'enterprise') {
    selectedPlan.value = plan;
    showEnterpriseForm.value = true;
    return;
  }

  if (plan === 'sandbox') {
    selectedPlan.value = plan;
    if (process.client) {
      globalThis.localStorage.setItem('sandbox_started', 'true');
    }
    return;
  }

  await startBillingCheckout(plan);
};

async function submitEnterpriseForm() {
  submittingEnterprise.value = true;

  try {
    const payload = {
      first_name: firstName.value,
      last_name: lastName.value,
      email: email.value,
      organization: company.value,
      company_size: companySize.value,
      job_title: jobTitle.value,
      industry: industry.value,
      use_case: useCase.value,
      features_of_interest: featuresOfInterest.value,
      current_tools: currentTools.value,
      interest_level: interestLevel.value,
      timeline: timeline.value,
      referral_source: referralSource.value,
      message: message.value,
      product_key: 'dartcloudfunctions',
      product_name: 'DartCloudFunctions',
      requested_plan: 'enterprise',
      source: 'dartcloudfunctions_plan_page',
    };

    await $api('/enterprise/enterprise-signup', {
      method: 'POST',
      data: payload,
    });

    toast.success('Enterprise request submitted.');
    showEnterpriseForm.value = false;
    enterpriseSubmitted.value = true;
  } catch (err) {
    console.error('Enterprise form error:', err);
    toast.error('Failed to submit enterprise request.');
  } finally {
    submittingEnterprise.value = false;
  }
}

const handleGetStarted = () => {
  if (selectedPlan.value === 'sandbox') {
    router.push('/sandbox');
    return;
  }

  if (selectedPlan.value === 'enterprise') {
    enterpriseSubmitted.value = true;
    return;
  }

  startBillingCheckout(selectedPlan.value);
};

const onProjectCreated = (data) => {
  showProjectCreate.value = false;
  globalThis.console.log('Project created:', data);

  if (selectedPlan.value === 'enterprise') {
    enterpriseSubmitted.value = true;
    return;
  }

  router.push(`/${selectedPlan.value}`);
};
</script>

<template>
  <DCFNavbar v-if="!showEnterpriseForm" />

  <form
    v-if="showEnterpriseForm"
    class="relative flex min-h-screen w-full items-center justify-center bg-cover bg-center px-6 py-16"
    :style="{ backgroundImage: `url(${bgImage})` }"
    @submit.prevent="submitEnterpriseForm"
  >
    <div class="absolute inset-0 bg-[#42489E]/75"></div>

    <div class="relative z-10 grid w-full max-w-6xl gap-8 md:grid-cols-[1fr_520px] md:items-start">
      <section class="pt-12 text-white md:pt-24">
        <img src="/icons/DCFlogo.png" alt="DCF Logo" class="mb-6 h-10 object-contain" />
        <h1 class="mb-4 text-3xl font-bold md:text-4xl">
          Run Codes at Scale,<br />
          Without Managing Servers
        </h1>
        <p class="max-w-lg text-gray-100">
          Deploy serverless functions for automation, APIs, and event processing.
          DartCloud Functions helps enterprises move faster without sacrificing reliability.
        </p>
      </section>

      <section class="max-h-[82vh] overflow-y-auto rounded-xl bg-white p-5 shadow-lg">
        <h2 class="mb-4 text-lg font-semibold text-[#42489E]">Enterprise Form</h2>

        <label class="mb-1 block text-sm font-medium text-gray-700">
          First Name <span class="text-red-500">*</span>
        </label>
        <input v-model="firstName" type="text" class="mb-3 w-full rounded-md border px-3 py-2 text-sm" required />

        <label class="mb-1 block text-sm font-medium text-gray-700">
          Last Name <span class="text-red-500">*</span>
        </label>
        <input v-model="lastName" type="text" class="mb-3 w-full rounded-md border px-3 py-2 text-sm" required />

        <label class="mb-1 block text-sm font-medium text-gray-700">
          Company Name <span class="text-red-500">*</span>
        </label>
        <input v-model="company" type="text" class="mb-3 w-full rounded-md border px-3 py-2 text-sm" required />

        <label class="mb-1 block text-sm font-medium text-gray-700">Job Title</label>
        <input v-model="jobTitle" type="text" class="mb-3 w-full rounded-md border px-3 py-2 text-sm" />

        <label class="mb-1 block text-sm font-medium text-gray-700">
          Email Address <span class="text-red-500">*</span>
        </label>
        <input v-model="email" type="email" class="mb-3 w-full rounded-md border px-3 py-2 text-sm" required />

        <label class="mb-1 block text-sm font-medium text-gray-700">Industry</label>
        <select v-model="industry" class="mb-3 w-full rounded-md border px-3 py-2 text-sm">
          <option value="">Select</option>
          <option>Technology</option>
          <option>Retail</option>
          <option>Finance</option>
          <option>Healthcare</option>
          <option>Media</option>
          <option>Other</option>
        </select>

        <label class="mb-1 block text-sm font-medium text-gray-700">
          What are you interested in? <span class="text-red-500">*</span>
        </label>
        <select v-model="useCase" class="mb-3 w-full rounded-md border px-3 py-2 text-sm" required>
          <option value="">Select</option>
          <option>AI APIs</option>
          <option>Developer Platform</option>
          <option>Enterprise Integration</option>
          <option>Custom Deployment</option>
          <option>Security / Compliance</option>
          <option>Other</option>
        </select>

        <fieldset class="mb-3 rounded-md border border-gray-200 p-3">
          <legend class="px-1 text-sm font-medium text-gray-700">Features Of Interest</legend>
          <label
            v-for="feature in enterpriseFeatureOptions"
            :key="feature"
            class="mt-2 flex items-start gap-2 text-sm text-gray-700"
          >
            <input v-model="featuresOfInterest" :value="feature" type="checkbox" class="mt-1" />
            <span>{{ feature }}</span>
          </label>
        </fieldset>

        <label class="mb-1 block text-sm font-medium text-gray-700">Current Tools</label>
        <input v-model="currentTools" type="text" class="mb-3 w-full rounded-md border px-3 py-2 text-sm" />

        <label class="mb-1 block text-sm font-medium text-gray-700">Interest Level</label>
        <select v-model="interestLevel" class="mb-3 w-full rounded-md border px-3 py-2 text-sm">
          <option value="">Select</option>
          <option>Ready to evaluate</option>
          <option>Planning a rollout</option>
          <option>Comparing vendors</option>
          <option>Just exploring</option>
        </select>

        <label class="mb-1 block text-sm font-medium text-gray-700">Estimated Timeline</label>
        <select v-model="timeline" class="mb-3 w-full rounded-md border px-3 py-2 text-sm">
          <option value="">Select</option>
          <option>Immediately</option>
          <option>1-3 months</option>
          <option>3-6 months</option>
          <option>6+ months</option>
          <option>Just exploring</option>
        </select>

        <label class="mb-1 block text-sm font-medium text-gray-700">How Did You Hear About Us?</label>
        <input v-model="referralSource" type="text" class="mb-3 w-full rounded-md border px-3 py-2 text-sm" />

        <label class="mb-1 block text-sm font-medium text-gray-700">
          Company Size <span class="text-red-500">*</span>
        </label>
        <select v-model="companySize" class="mb-3 w-full rounded-md border px-3 py-2 text-sm" required>
          <option value="">Select</option>
          <option>1 - 10</option>
          <option>11 - 50</option>
          <option>51 - 200</option>
          <option>201 - 500</option>
          <option>500+</option>
        </select>

        <label class="mb-1 block text-sm font-medium text-gray-700">
          Message <span class="text-red-500">*</span>
        </label>
        <textarea v-model="message" rows="3" class="mb-3 w-full rounded-md border px-3 py-2 text-sm" required></textarea>

        <button
          type="submit"
          class="mt-2 w-full rounded-md bg-[#42489E] py-2 text-sm text-white hover:bg-[#4338ca] disabled:cursor-not-allowed disabled:opacity-60"
          :disabled="submittingEnterprise"
        >
          {{ submittingEnterprise ? 'Submitting...' : 'Contact Sales' }}
        </button>
      </section>
    </div>
  </form>

  <ProjectCreate v-else-if="showProjectCreate" @created="onProjectCreated" />

  <main
    v-else-if="enterpriseSubmitted"
    class="mx-auto mt-32 max-w-3xl rounded-lg bg-white p-8 text-center shadow-sm"
  >
    <h1 class="text-2xl font-semibold text-gray-900">Enterprise request received</h1>
    <p class="mt-4 text-gray-600">
      Our team will review your request and follow up with the next steps for
      contract-led Enterprise access. Enterprise workspaces are not activated
      until the agreement and payment process is complete.
    </p>
    <button
      class="mt-8 rounded bg-[#42489E] px-5 py-2 text-white hover:bg-[#4338ca]"
      @click="enterpriseSubmitted = false; selectedPlan = null"
    >
      Back to plans
    </button>
  </main>

  <WelcomeDCF
    v-else-if="selectedPlan && selectedPlan !== 'enterprise'"
    :plan="selectedPlan"
    @get-started="handleGetStarted"
  />

  <main v-else class="mx-auto mt-32 max-w-[1400px] rounded-lg bg-white p-6 md:p-12">
    <section class="flex flex-col justify-between gap-4 pb-6 md:flex-row md:items-center">
      <div>
        <h2 class="text-xl font-semibold md:text-2xl">
          Select Your DartCloud Functions Subscription
        </h2>
        <p class="pt-2 text-gray-500">
          Choose the annual plan that matches your deployment stage.
        </p>

        <p class="mt-4 text-sm text-gray-500">
          Customer promotion codes are entered directly in Stripe checkout.
        </p>
      </div>

      <span class="inline-flex w-fit items-center rounded-full bg-[#ECEBF5] px-4 py-2 text-sm font-medium text-[#42489E]">
        Annual billing
      </span>
    </section>

    <section class="grid grid-cols-1 gap-6 pt-8 md:grid-cols-3">
      <article class="flex h-full flex-col justify-between rounded-lg border border-gray-300 p-6 shadow-sm transition-all hover:shadow-md">
        <div>
          <h3 class="pb-1 text-lg font-semibold">Standard</h3>
          <p class="text-2xl font-bold">
            $24 <span class="text-sm font-normal text-gray-500">per year</span>
          </p>
          <hr class="my-4" />
          <p class="pb-2 font-semibold text-gray-700">Features</p>
          <ul class="grid gap-y-2 text-sm text-gray-600">
            <li>Unlimited Projects</li>
            <li>Unlimited Functions</li>
            <li>Managed Dart deployments</li>
            <li>GCP deployment target</li>
            <li>Plan upgrades supported</li>
            <li>Deployment logs</li>
          </ul>
        </div>
        <button
          class="mt-4 w-full rounded bg-[#42489E] py-2 text-white transition-colors hover:bg-[#4338ca]"
          @click="selectPlan('standard')"
        >
          Sign Up
        </button>
      </article>

      <article class="relative flex h-full flex-col justify-between rounded-lg border border-gray-300 p-6 shadow-md transition-all hover:shadow-lg">
        <div>
          <h3 class="pb-1 text-lg font-semibold">Enhanced</h3>
          <p class="text-2xl font-bold">
            $288 <span class="text-sm font-normal text-gray-500">per year</span>
          </p>
          <div class="absolute right-2 top-2 rounded border border-gray-300 bg-black px-2 py-1 text-xs font-semibold text-white">
            Most Popular
          </div>
          <hr class="my-4" />
          <p class="pb-2 font-semibold text-gray-700">Features</p>
          <ul class="grid gap-y-2 text-sm text-gray-600">
            <li>Deployment and status summaries</li>
            <li>Unlimited Projects</li>
            <li>Unlimited Functions</li>
            <li>Managed Dart deployments</li>
            <li>GCP, AWS, and Azure targets</li>
            <li>Plan upgrades supported</li>
            <li>Deployment logs</li>
          </ul>
        </div>
        <button
          class="mt-4 w-full rounded bg-[#42489E] py-2 text-white transition-colors hover:bg-[#4338ca]"
          @click="selectPlan('enhanced')"
        >
          Sign Up
        </button>
      </article>

      <article class="flex h-full flex-col justify-between rounded-lg border border-gray-300 p-6 shadow-sm transition-all hover:shadow-md">
        <div>
          <h3 class="pb-1 text-lg font-semibold">Enterprise</h3>
          <p class="text-2xl font-bold">
            Custom <span class="text-sm font-normal text-gray-500">pricing</span>
          </p>
          <hr class="my-4" />
          <p class="pb-2 font-semibold text-gray-700">Features</p>
          <ul class="grid gap-y-2 text-sm text-gray-600">
            <li>Custom user and team terms</li>
            <li>Unlimited Functions</li>
            <li>Contract-led compliance planning</li>
            <li>Premium integrations by agreement</li>
            <li>Enterprise GKE runtime target</li>
            <li>GCP, AWS, and Azure deployment targets</li>
          </ul>
        </div>
        <button
          class="mt-4 w-full rounded bg-[#42489E] py-2 text-white hover:bg-[#4338ca]"
          @click="selectPlan('enterprise')"
        >
          Contact Sales
        </button>
      </article>
    </section>

    <section class="mt-8 flex flex-col items-start justify-between gap-4 rounded-lg bg-gray-100 p-6 md:flex-row md:items-center">
      <div>
        <h3 class="text-lg font-medium">
          Start your 7-day free <span class="font-bold text-indigo-700">Sandbox</span> Plan
        </h3>
        <p class="pt-1 text-sm text-gray-600">
          Try DartCloudFunctions before choosing a paid plan.
        </p>
      </div>
      <button
        class="rounded bg-[#42489E] px-4 py-2 text-white hover:bg-[#4338ca]"
        @click="selectPlan('sandbox')"
      >
        Get started
      </button>
    </section>
  </main>
</template>
