<script setup>
import { shallowRef } from 'vue';
import PlanComponent from '@/components/shared/SettingsPlan.vue';

const activeView = shallowRef('Team');

const switchView = (view) => {
  activeView.value = view;
};

const openUpgradePlan = () => {
  activeView.value = 'Plan';
};
</script>

<template>
  <div class="flex flex-col md:flex-row">
    <div class="pt-20 w-full md:w-40 md:h-screen p-6 border-b md:border-r border-gray-200">
      <ul>
        <li @click="switchView('Password')" class="cursor-pointer text-gray-500 py-2 hover:text-black">Password</li>
        <div class="w-4/5 border-t border-gray-200 mt-4"></div>

        <li @click="switchView('Team')" class="cursor-pointer font-semibold text-[#42489E] py-2 hover:text-black">Team</li>
        <div class="w-4/5 border-t border-gray-200 mt-4"></div>

        <li @click="switchView('Plan')" class="cursor-pointer text-gray-500 py-2 hover:text-black">Plan</li>
        <div class="w-4/5 border-t border-gray-200 mt-4"></div>
      </ul>
    </div>

    <div class="pt-24 flex-1">
      <PlanComponent v-if="activeView === 'Plan'" />

      <div v-else-if="activeView === 'Team'" class="p-4 md:p-8">
        <div class="relative w-full flex justify-center items-center flex-col">
          <img src="/images/teamgroupimg.png" alt="Background Image" class="pb-12" />
          <div class="text-center">
            <div class="text-black pb-4 text-2xl font-semibold">
              You’ll need to have Enhanced or Entreprise <br /> Membership to access to this feature
            </div>
            <div class="text-gray-500 pb-6">
              Extend an invitation to a friend or colleague to <br /> collaborate on your function. Share the creativity and <br /> make your function even better together!
            </div>
            <button
              @click="openUpgradePlan"
              class="bg-[#42489E] text-white px-4 py-2 rounded-sm"
            >
              Upgrade Membership
            </button>
          </div>
        </div>
      </div>

      <div v-else-if="activeView === 'Password'" class="p-4 md:p-8">
        <div class="relative w-full flex justify-center items-center flex-col">
          <img src="/images/teamgroupimg.png" alt="Background Image" class="pb-12" />
          <div class="text-center">
            <div class="text-black pb-4 text-2xl font-semibold">
              You’ll need to have Enhanced or Entreprise <br /> Membership to access to this feature
            </div>
            <div class="text-gray-500 pb-6">
              Extend an invitation to a friend or colleague to <br /> collaborate on your function. Share the creativity and <br /> make your function even better together!
            </div>
            <button
              @click="openUpgradePlan"
              class="bg-[#42489E] text-white px-4 py-2 rounded-sm"
            >
              Upgrade Membership
            </button>
          </div>
        </div>
      </div>
    </div>
  </div>
</template>

<style scoped>
.fixed-width {
  width: 6rem;
  min-width: 6rem;
  max-width: 6rem;
  overflow: hidden;
}
</style>
