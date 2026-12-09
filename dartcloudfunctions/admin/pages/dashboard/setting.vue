
<template>
  <div class="flex min-h-screen rounded-lg bg-white m-4">
    
    <aside class="w-64 bg-white border-r p-2 ">
      <div class="  text-xl  ">Setting</div>
      <p class="text-sm text-gray-500 ">View and edit your personal informations , teams, plans and more .</p>
      <div class="flex items-center gap-2 w-full mt-3 ">
        <div class="relative gap-2 w-full">
          <input
            v-model="searchQuery"
            type="text"
            placeholder="Search..."
            class="pl-6 pr-3 py-2 border border-gray border-radius8 focus:outline-none mr-3"
          />
          <span class="absolute left-1 top-2.5 text-gray-400"
            ><img src="/assets/images/search.png" alt="" class="w-auto" />
          </span>
          <span
            class="absolute right-2 top-2.5 mr-2 text-xs text-gray-500 bg-gray-100 px-1.5 py-0.5 rounded"
          >
            ⌘1
          </span>
        </div>

       
      </div>
      <nav class="p-4">
        <ul class="space-y-2">
          <li
            v-for="tab in tabs"
            :key="tab.key"
            @click="activeTab = tab.key"
            :class="[
              'cursor-pointer px-4 py-2 rounded-[20px] hover:bg-gray-100 ',
              activeTab === tab.key ? 'bg-[#F5F7FA] font-medium' : ''
            ]"
          >
            <div class="flex items-center gap-2">
              <div class="">
        <img :src="tab.image" alt="" class="w-auto" />
              </div>
              <span>{{ tab.label }}</span>
            </div>
          </li>
        </ul>
      </nav>
    </aside>


    <main class="flex-1 p-8">
      <div v-if="activeTab === 'general'">
      <General/>
      </div>

      <div v-else-if="activeTab === 'password'">
      <Password/>
      </div>
    </main>
  </div>
</template>

<script setup>
import { ref } from 'vue'
import general from "~/assets/images/genral.png"
import password from "~/assets/images/password.png"
import General from "~/components/settings/general.vue"
import Password from '~/components/settings/password.vue'
const activeTab = ref('general')

const tabs = [
  { key: 'general', label: 'General', image: general },
  { key: 'password', label: 'Password', image: password },
 
]
definePageMeta({
  layout: "admin",
});
</script>

<style scoped>
/* Optional: custom scrollbar */
aside::-webkit-scrollbar {
  width: 6px;
}
aside::-webkit-scrollbar-thumb {
  background-color: #ccc;
  border-radius: 3px;
}
</style>
