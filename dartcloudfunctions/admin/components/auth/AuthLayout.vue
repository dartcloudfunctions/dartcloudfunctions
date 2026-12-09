<script setup>
import { ref, watch } from 'vue';
import ForgotPswLayout from './ForgotPswLayout.vue';
import SocialLogins from './SocialLogins.vue';
import { showToast } from '~/utils/toast';
import PersonIcon from '~/assets/icons/person-print.png'

import { signInWithSSO } from '~/services/ssoAuth'

const emit = defineEmits(['stage-change']);

// Form Data
const email = ref('');
const password = ref('');
const confirmPassword = ref('');
const isPasswordVisible = ref(false);
const isConfirmPasswordVisible = ref(false);

// State
const loading = ref(false);
const stage = ref('login');
const errorMsg = ref('');

// Watch stage changes
watch(stage, val => {
  emit('stage-change', val);
  errorMsg.value = '';
});

const togglePasswordVisibility = () => (isPasswordVisible.value = !isPasswordVisible.value);
const toggleConfirmPasswordVisibility = () => (isConfirmPasswordVisible.value = !isConfirmPasswordVisible.value);

// -----------------------------
// 🔹 NATIVE FIREBASE AUTH SUBMIT
// -----------------------------
async function handleSSOSignIn() {

  errorMsg.value = ''
  loading.value = true

  try {

    await signInWithSSO()

    showToast?.success('SSO Login successful!')
    await navigateTo('/admin')

  } catch (err) {

    console.error(err)

    if (err.code === 'auth/popup-blocked') {
      errorMsg.value = 'Popup blocked. Allow popups.'
    }
    else if (err.code === 'auth/popup-closed-by-user') {
      errorMsg.value = 'Login cancelled.'
    }
    else {
      const backendError =
        err?.response?.data?.error || err?.message || '';

      // 🔴 Handle deactivated account
      if (
        backendError.toLowerCase().includes('deactivated')
      ) {
        errorMsg.value =
          'Your account has been deactivated by a super user. Please contact your administrator.';
      }

      // 🔴 Handle generic 403
      else if (err?.response?.status === 403) {
        errorMsg.value =
          'Access denied. Please ensure your account has permission to log in.';
      }

      // 🔴 Fallback
      else {
        errorMsg.value = backendError || 'Something went wrong. Please try again.';
      }
    }

  } finally {
    loading.value = false
  }
}

// -----------------------------
// 🔹 FORGOT PASSWORD & MAGIC LINK
// -----------------------------
async function handleForgotPassword() {
  errorMsg.value = '';
  if (!email.value) return errorMsg.value = 'Please enter your email.';

  loading.value = true;
  try {
    await sendPasswordResetEmail(email.value);
    showToast?.success('Reset link sent!');
    stage.value = 'login';
  } catch (err) {
    errorMsg.value = err.message;
  } finally {
    loading.value = false;
  }
}

async function handleMagicLink() {
  if (!email.value) return errorMsg.value = 'Enter your email first';

  loading.value = true;
  try {
    await sendMagicLink(email.value);
    showToast?.success('Magic link sent to your email!');
  } catch (err) {
    errorMsg.value = err.message;
  } finally {
    loading.value = false;
  }
}
</script>


<template>
  <div class="flex flex-col justify-center items-start flex-grow px-4 sm:px-6 lg:px-8 w-full">

    <!-- FORGOT PASSWORD VIEW -->
    <ForgotPswLayout v-if="stage === 'forgot'" @go-back="stage = 'login'"
      @send-reset="val => { email = val; handleForgotPassword(); }" />

    <!-- MAIN AUTH VIEW -->
    <div v-else class="w-full max-w-[560px] space-y-8 mx-auto">

      <!-- HEADER -->
      <div>
        <div class="flex justify-center">
          <!-- LOGO PLACEHOLDER -->
          <img :src="PersonIcon" alt="">
        </div>

        <h5 class="mt-6 text-3xl text-gray-900 text-center">
          {{ stage === 'signup' ? 'Create your account' : 'Login to your account' }}
        </h5>
        <p class="mt-2 text-sm text-gray-600 text-center">
          {{ stage === 'signup' ? 'Enter your details to register.' : 'Enter your details to login.' }}
        </p>
      </div>

      <!-- FORM -->
      <form class="mt-8 space-y-6" @submit.prevent="handleSSOSignIn" novalidate>

        <!-- Error Banner -->
        <div v-if="errorMsg" class="p-3 text-sm text-red-600 bg-red-50 border border-red-200 rounded-md text-center">
          {{ errorMsg }}
        </div>

        <!-- EMAIL -->
        <div>
          <label class="flex items-center gap-1 text-[14px] leading-[20px] font-medium text-gray-700 font-inter">
            Email Address <span class="text-red-500">*</span>
          </label>
          <div class="relative w-full h-[50px] mt-1">
            <input v-model="email" @input="errorMsg = ''" type="email" placeholder="name@example.com"
              class="appearance-none block w-full h-full rounded-[10px] border border-gray-300 px-4 pt-[15px] pb-[15px] text-gray-900 placeholder-gray-500 focus:outline-none focus:ring-indigo-500 focus:border-indigo-500 sm:text-sm" />
          </div>
        </div>

        <!-- PASSWORD -->
        <div>
          <label class="flex items-center gap-1 text-[14px] leading-[20px] font-medium text-gray-700 font-inter">
            {{ stage === 'signup' ? 'Create Password' : 'Password' }} <span class="text-red-500">*</span>
          </label>
          <div class="relative w-full h-[50px] mt-1">
            <input v-model="password" @input="errorMsg = ''" :type="isPasswordVisible ? 'text' : 'password'"
              placeholder="........"
              class="appearance-none block w-full h-full rounded-[10px] border border-gray-300 px-4 pt-[15px] pb-[15px] text-gray-900 placeholder-gray-500 focus:outline-none focus:ring-indigo-500 focus:border-indigo-500 sm:text-sm" />

            <button type="button" @click="togglePasswordVisibility"
              class="absolute inset-y-0 right-3 flex items-center text-gray-400 focus:outline-none">
              <span class="text-xs">{{ isPasswordVisible ? 'Hide' : 'Show' }}</span>
            </button>
          </div>
        </div>

        <!-- CONFIRM PASSWORD (Signup Only) -->
        <div v-if="stage === 'signup'">
          <label class="flex items-center gap-1 text-[14px] leading-[20px] font-medium text-gray-700 font-inter">
            Confirm Password <span class="text-red-500">*</span>
          </label>
          <div class="relative w-full h-[50px] mt-1">
            <input v-model="confirmPassword" @input="errorMsg = ''"
              :type="isConfirmPasswordVisible ? 'text' : 'password'" placeholder="........"
              class="appearance-none block w-full h-full rounded-[10px] border border-gray-300 px-4 pt-[15px] pb-[15px] text-gray-900 placeholder-gray-500 focus:outline-none focus:ring-indigo-500 focus:border-indigo-500 sm:text-sm" />
            <button type="button" @click="toggleConfirmPasswordVisibility"
              class="absolute inset-y-0 right-3 flex items-center text-gray-400 focus:outline-none">
              <span class="text-xs">{{ isConfirmPasswordVisible ? 'Hide' : 'Show' }}</span>
            </button>
          </div>
        </div>

        <!-- Forgot Password Link -->
        <div v-if="stage === 'login'" class="flex justify-end text-sm mt-1">

        </div>

        <!-- Submit Button -->
        <div class="space-y-4">
          <!-- <button
            v-if="stage === 'login'"
            type="button"
            @click="handleEmailPasswordLogin"
            class="w-full h-12 flex justify-center items-center py-[14px] px-[10px] border text-sm font-medium rounded-[10px] text-white bg-[#42489E] hover:bg-[#373c89]">
            Login
          </button> -->
          <!-- <div class="flex justify-center text-sm mt-1 mb-4">
            <span class="px-2 text-gray-500">Or {{ stage === 'login' ? 'login' : 'create account' }} with</span>
          </div> -->
          <button type="submit" :disabled="loading"
            class="w-full h-12 flex justify-center items-center py-[14px] px-[10px] border text-sm font-medium rounded-[10px] text-white bg-[#42489E] hover:bg-[#373c89]">
            Login with SSO
          </button>

          <!-- <button
            v-if="stage === 'login'"
            type="button"
            @click="handleMagicLink"
            class="w-full h-12 flex justify-center items-center py-[14px] px-[10px] border border-gray-300 text-sm font-medium rounded-[10px] text-gray-700 hover:bg-gray-50">
            Login with Magic Link
          </button> -->
        </div>
      </form>

      <!-- 🔹 TOGGLE AUTH STATE & SOCIALS -->
      <!-- <div class="mt-4 w-full">
        <div class="flex justify-center text-sm">
          <span v-if="stage === 'login'" class="px-2 text-gray-500">
            Don't have an account?
            <button @click="switchStage('signup')" class="text-[#42489E] hover:underline">Sign Up</button>
          </span>
          <span v-if="stage === 'signup'" class="px-2 text-gray-500">
            Already have an account?
            <button @click="switchStage('login')" class="text-[#42489E] hover:underline">Login</button>
          </span>
        </div> -->


      <!-- 🔹 SOCIAL BUTTONS -->
      <!-- <SocialLogins
            @success="() => router.push('/admin')"
            @error="(e) => errorMsg = e.message" 
        /> -->
      <!-- </div> -->

    </div>
  </div>
</template>
