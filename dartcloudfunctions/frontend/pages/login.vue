<script setup>
/* =======================================================
   🧩 Component Definition
======================================================= */
defineOptions({ name: 'LoginPage' })

/* =======================================================
   📦 Imports
======================================================= */
import { ref, computed } from 'vue'
import AuthLayout from '../components/auth/AuthLayout.vue'
import ForgotPswLayout from '@/components/auth/ForgotPswLayout.vue'

/* =======================================================
   📊 State Management
======================================================= */
const showForgotPswLayout = ref(false)
const currentStage = ref('login')

/* =======================================================
   🧠 Computed Properties
======================================================= */
const headingText = computed(() => {
  if (showForgotPswLayout.value || currentStage.value === 'forgot') return 'Welcome Back'
  if (currentStage.value === 'mfa') return 'Two-Factor Verification'
  if (currentStage.value === 'signup') return 'Welcome Back'
  return 'Welcome Back'
})

const subText = computed(() => {
  if (showForgotPswLayout.value || currentStage.value === 'forgot') return 'Reset Password'
  if (currentStage.value === 'mfa') return 'Enter the code sent to your phone'
  if (currentStage.value === 'signup') return 'Create New Password'
  return 'Kindly Enter Your Details To Continue'
})

/* =======================================================
   ⚙️ Methods
======================================================= */
const handleResetSent = () => {
  showForgotPswLayout.value = true
}
</script>

<template>
  <div class="flex min-h-screen bg-white">
    <!-- 🖼️ Left Image Section -->
    <img
      src="/images/DCFLoginBackground.png"
      alt="Background"
      class="sticky top-0 hidden h-screen w-full lg:block lg:w-[60%]"
    />

    <!-- 🧭 Right Content Section -->
    <div class="flex w-full flex-col px-16 py-20 lg:w-[70%]">
      <!-- 🔹 Logo -->
      <img
        src="/icons/DCFColored.svg"
        alt="DCF Logo"
        class="h-[40px] w-[300px]"
      />

      <div class="mt-20" />

      <!-- 🔹 Forgot Password Layout -->
      <ForgotPswLayout
        v-if="showForgotPswLayout"
        @go-back="showForgotPswLayout = false"
        @send-reset="handleResetSent"
      />

      <!-- 🔹 Auth Layout -->
      <AuthLayout
        v-else
        :show-forgot-password-button="true"
        @forgot-password="showForgotPswLayout = true"
        @stage-change="currentStage = $event"
      >
        <!-- 🔸 Forgot Password Link -->
        <template #confirm-password>
          <div class="pt-4" />
          <button
            @click="showForgotPswLayout = true"
            class="cursor-pointer text-sm text-[#42489E] hover:text-[#2d316e]"
          >
            Forgot password?
          </button>
        </template>

        <!-- 🔸 Auth Buttons -->
        <template #register-button>Log In</template>

        <!-- 🔸 Login Link -->
        <template #login-link>
          Don’t have an account?
          <a href="/register" class="text-[#42489E]">Sign up</a>
        </template>

        <!-- 🔸 Keep Logged In Checkbox -->
        <template #keep-logged-in>
          <div class="mb-4 flex items-center">
            <input id="keep-logged-in" type="checkbox" class="mr-2" />
            <label for="keep-logged-in" class="text-sm text-gray-600">
              Keep me logged in
            </label>
          </div>
        </template>
      </AuthLayout>
    </div>
  </div>
</template>
