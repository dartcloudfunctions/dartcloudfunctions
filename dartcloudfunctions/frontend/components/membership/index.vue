<script setup lang="ts">
import { ref, onMounted } from "vue";
import { useRouter, useRoute } from "vue-router";
import { useNuxtApp } from "nuxt/app"; 
import { useToast } from "vue-toastification";

import { useCheckout } from "~/composables/useCheckout";
import SignupModal from "./signupModal.vue"; 

const { startCheckout } = useCheckout();
const { $api } = useNuxtApp() as any;
const router = useRouter();
const route = useRoute();
const toast = useToast();
const isModalOpen = ref(false);

// @ts-ignore
definePageMeta({
  layout: "membership",
});

const showModal = () => {
  isModalOpen.value = true;
};

// Allow forcing the Additional Details modal via query param for QA
onMounted(() => {
  const q = (route.query?.details ?? "").toString().toLowerCase();
  if (q === "1" || q === "true") {
    isModalOpen.value = true;
  }
});


const sandbox = async () => {
  try {
    const authUserRaw = localStorage.getItem("auth_user");
    const authUser = authUserRaw ? JSON.parse(authUserRaw) : null;

    const res = await $api("/api/sandbox/subscribe", {
      method: "POST",
      body: {
        email: authUser?.email,
        name: "My Sandbox",
      },
    });

    if (res.success) {
      localStorage.setItem("sandbox", JSON.stringify(res.tenant));
      setTimeout(() => {
        router.push("/membership/membership-paid");
      }, 100); 
      toast.success(res.message);
    } else {
      toast.error(res.message);
    }
  } catch (error: any) {
    console.error("error:", error.data || error.message);
    toast.error(error.data?.message || "Please try again.");
  }
};

const alertShow = () => {
  toast.warning('This membership action is not available.')
  return;
}
</script>

<template>
  <div class="min-h-screen flex items-center justify-center pt-6 pr-16 pb-6 pl-16">
    <div class="card bg-white w-screen rounded-lg">
      <div class="card-body p-6 md:p-10">
        <!-- Header -->
        <div class="flex flex-col md:flex-row justify-between items-start md:items-center mb-10 md:mb-12">
          <div class="mb-6 md:mb-0 md:pr-6">
            <h5 class="text-3xl md:text-3xl text-gray-800 mb-2 leading-tight">
              Select Your DartCloud Functions Subscription
            </h5>
            <p class="text-gray-600 text-base md:text-lg max-w-xl">
              Choose the annual plan that matches your deployment stage.
            </p>
          </div>
        </div>

        <!-- Plans Grid -->
        <div class="flex flex-wrap -mx-2 lg:-mx-4">
          
          <!-- Standard -->
          <div class="w-full md:w-1/2 lg:w-1/3 px-2 lg:px-4 mb-8">
            <div class="bg-white rounded-xl shadow-lg p-6 md:p-8 flex flex-col h-full">
              <div class="flex items-center gap-2 mb-2">
                <h6 class="text-2xl text-gray-800">Standard</h6>
                <span class="-rotate-12 bg-[#42489E] text-white px-2.5 py-0.5 rounded-full shadow">
                  Billed annually
                </span>
              </div>
              <p class="text-2xl text-gray-900 mb-1">
                $24
                <span class="text-sm font-normal text-gray-500">per year</span>
              </p>
              <hr />
              <p class="text-1xl text-gray-800 font-normal mt-3 mb-3 min-h-[10px]">Features</p>
              
              <ul class="space-y-3 text-gray-600 mb-8 flex-grow">
                 <li class="flex items-center">Unlimited Projects</li>
                 <li class="flex items-center">Unlimited Functions</li>
                 <li class="flex items-center">Managed Dart deployments</li>
                 <li class="flex items-center">GCP deployment target</li>
                 <li class="flex items-center">Plan upgrades supported</li>
                 <li class="flex items-center">Deployment logs</li>
              </ul>
           
               <button
                   @click.prevent.stop="startCheckout('standard')"
                   data-cy="button-sign-up-standard"
                   class="w-full bg-[#42489E] hover:bg-[#353A89] text-white py-3 px-6 rounded-lg transition duration-150 text-center"
                >
                  Sign Up
                </button>
            </div>
          </div>

          <!-- Enhanced -->
          <div class="w-full md:w-1/2 lg:w-1/3 px-2 lg:px-4 mb-8">
            <div class="bg-white rounded-xl shadow-lg p-6 md:p-8 flex flex-col h-full">
              <div class="flex items-center gap-1.5 mb-2">
                <h6 class="text-2xl text-gray-800">Enhanced</h6>
                <span class="-rotate-12 bg-[#42489E] text-white px-2.5 py-0.5 rounded-full shadow">
                  Billed annually
                </span>
              </div>
              <div class="flex items-center justify-between mb-3">
                <p class="text-2xl text-gray-900">$288 <span class="text-sm font-normal text-gray-500">per year</span></p>
                <button class="whitespace-nowrap px-4 py-1.5 border-2 border-black rounded-lg bg-black text-white text-sm font-medium hover:bg-gray-900 transition">Most Popular</button>
              </div>
              <hr />
              <p class="text-1xl text-gray-800 font-normal mt-3 mb-3 min-h-[10px]">Features</p>
              <ul class="space-y-3 text-gray-600 mb-8 flex-grow">
                 <li class="flex items-center">Deployment and status summaries</li>
                 <li class="flex items-center">Unlimited Projects</li>
                 <li class="flex items-center">Unlimited Functions</li>
                 <li class="flex items-center">Managed Dart deployments</li>
                 <li class="flex items-center">GCP, AWS, and Azure targets</li>
                 <li class="flex items-center">Plan upgrades supported</li>
                 <li class="flex items-center">Deployment logs</li>
              </ul>
              <button
                @click.prevent.stop="startCheckout('enhanced')"
                class="mt-auto w-full bg-[#42489E] text-white py-3 px-6 rounded-lg hover:bg-[#353A89] transition duration-150 text-center"
              >
                Sign Up
              </button>
            </div>
          </div>

          <!-- Enterprise -->
          <div class="w-full md:w-1/2 lg:w-1/3 px-2 lg:px-4 mb-8">
            <div class="bg-white rounded-xl shadow-lg p-6 md:p-8 flex flex-col h-full">
              <div class="flex items-center gap-2 mb-2">
                <h6 class="text-2xl text-gray-800">Enterprise</h6>
                <span class="-rotate-12 bg-[#42489E] text-white px-2.5 py-0.5 rounded-full shadow">Billed annually</span>
              </div>
              <p class="text-2xl text-gray-900 mb-1">Custom <span class="text-sm font-normal text-gray-500">pricing</span></p>
              <hr />
              <p class="text-1xl text-gray-800 font-normal mt-3 mb-3 min-h-[10px]">Features</p>
              <ul class="space-y-3 text-gray-600 mb-8 flex-grow">
                 <li class="flex items-center">Custom user and team terms</li>
                 <li class="flex items-center">Unlimited Functions</li>
                 <li class="flex items-center">Contract-led compliance planning</li>
                 <li class="flex items-center">Premium integrations by agreement</li>
                 <li class="flex items-center">Enterprise GKE runtime target</li>
                 <li class="flex items-center">GCP, AWS, and Azure deployment targets</li>
              </ul>
              <button
                 @click="alertShow()"
                class="mt-auto w-full bg-[#42489E] text-white py-3 px-6 rounded-lg hover:bg-[#353A89] transition duration-150 text-center"
              >
                Contact Sales
              </button>
            </div>
          </div>
        </div>

        <!-- Sandbox -->
        <div class="flex flex-col md:flex-row justify-between items-start md:items-center mb-10 md:mb-12">
          <div class="mb-6 md:mb-0 md:pr-6">
            <h6 class="text-2xl md:text-2xl text-gray-800 mb-2 leading-tight">
              Start your 7-days free <span class="text-black">Sandbox</span> Plan
            </h6>
          </div>
          <div class="flex flex-col sm:flex-row justify-center items-center gap-4">
            <button class="w-full sm:w-auto px-6 py-3 text-base font-medium rounded-lg text-gray-500 bg-white border border-gray-300 hover:bg-gray-50 transition duration-150">Learn more</button>
            <button @click="sandbox" data-cy="button-get-started" class="w-full sm:w-auto px-6 py-3 text-base font-medium rounded-lg text-white bg-[#42489E] hover:bg-[#42489E] transition duration-150">Get started</button>
          </div>
        </div>
      </div>
    </div>
  </div>
  <SignupModal :isOpen="isModalOpen" @close="isModalOpen = false" />
</template>
