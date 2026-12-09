<template>
  <div>
    <GlobalLoader />
    <NuxtLayout>
    <NuxtPage />
  </NuxtLayout>
  </div>
  
</template>

<script setup>


useHead({
  link: [
    {
      rel: 'stylesheet',
      href: 'https://api.fontshare.com/v2/css?f[]=satoshi@400,500,700&display=swap',
    },
  ],
})
import GlobalLoader from '~/components/GlobalLoader.vue'

</script>