<script setup>
import { onMounted } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { verifyMagicLink } from '~/services/auth.js'

const route = useRoute()
const router = useRouter()

onMounted(async () => {
  const token = route.query.token

  if (!token) {
    console.error('Magic token missing')
    return
  }

  try {
    await verifyMagicLink(token)
    router.push('/admin')
  } catch (e) {
    console.error('Magic link verification failed:', e)
  }
})
</script>

<template>
  <div class="h-screen flex items-center justify-center">
    Verifying magic link...
  </div>
</template>
