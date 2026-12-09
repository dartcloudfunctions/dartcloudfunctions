<script setup>

</script>

<template>
<div class="relative w-full">
  <!-- Background Image -->
  <img src="/images/blurrschedule.png" alt="Stan Schedules" class="  w-full" />

  <!-- Overlay Section -->
  <div class="absolute inset-0 flex flex-col items-center justify-center gap-4  p-6">
    <img src="/icons/Crown.png" alt="Crown" class="w-12 h-12" />
    <div class="text-center text-xl font-bold pb-4">
      Upgrade To Access the full features and create more functions
    </div>
    <button @click="openUpgradePlan" class="px-4 py-2 text-white bg-[#42489E] rounded-sm">
      Upgrade Plan
    </button>
  </div>
</div>

</template>
