<script setup lang="ts">
import Featuredata from "~/components/admin/feature-flag/featuredata.vue";

definePageMeta({
  layout: "admin",
});
</script>

<template>
  <div class="min-h-screen bg-[#F8F8F8] p-6 ">
    <div class="flex gap-3">
      <!-- <div
        class="flex items-center space-x-2 h-12 w-12 px-2 py-2 bg-[#E5E5E5] rounded-full"
      >
        <img src="/assets/images/flag.png" alt="" class="h-9 w-auto" />
      </div> -->
      <div>
        <div class="flex gap-3"><img src="/assets/images/enable.png" alt="" class="h-8 w-auto" />
        <h1 class="font-satoshi font-medium text-2xl font-bold ">Feature Flags</h1></div>
        <p class="text-sm text-gray-500">
          Control the IntelliToggle runtime flags used by DartCloudFunctions.
        </p>
      </div>
    </div>
    <Featuredata />
     
  </div>
</template>
