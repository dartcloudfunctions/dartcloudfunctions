<script setup>
/* =======================================================
   ⚙️ Component Definition
======================================================= */
defineOptions({ name: 'LoginView' })

/* =======================================================
   📦 Imports
======================================================= */
import { onMounted } from 'vue'
import { navigateTo } from '#app'

/* =======================================================
   🚀 Lifecycle Hooks
======================================================= */
onMounted(() => {
  navigateTo('/login')
})
</script>

<template>
  <div class="flex min-h-screen items-center justify-center bg-gray-100">
    <h1 class="text-3xl font-bold text-blue-600">
      Login Page
    </h1>
    <!-- Insert login form here -->
  </div>
</template>
