<script setup lang="ts">
import { ref } from "vue";
import KeyDetail from "~/components/admin/feature-flag/keydetail.vue";
import UsageBarChart from "~/components/admin/feature-flag/barchart.vue";
import Setting from "~/components/admin/feature-flag/setting.vue";
const activeTab = ref("settings");
const isOn = ref(true);

function toggle() {
  isOn.value = !isOn.value;
}
definePageMeta({
  layout: "admin",
});
</script>
<template>
  <div class="container mx-auto p-4">
    <div class="flex flex-wrap -mx-2">
      <!-- Column 1: 8/12 -->
      <div class="w-full md:w-8/12 px-2">
        <div class="flex gap-3">
          <div class="">
            <img src="/assets/images/enable.png" alt="" class="w-auto" />
          </div>
          <div>
            <h1 class="text-2xl font-bold ">
              enable-new-ui details
            </h1>
          </div>
        </div>
        <div class="text-sm text-gray-500 mb-2 flex gap-2 mt-3">
          <div class="flex gap-2">
            <img src="/assets/images/mail.png" alt="" class="w-auto" /><span
              >Flag List</span
            >
          </div>
          /
          <div class="flex gap-2">
            <img src="/assets/images/mail.png" alt="" class="w-auto" /><span
              >enable-new-ui</span
            >
          </div>
          /
        </div>
        <div class="p-6 bg-white rounded shadow-md w-full">
          <!-- Breadcrumb -->

          <!-- Title and Actions -->
          <div class="flex justify-between items-center mb-4">
            <h1 class="text-xl  text-gray-800">Enable-New-Ui</h1>
            <div class="flex items-center gap-2">
              <div
                @click="toggle"
                class="relative inline-flex items-center h-5 w-10 rounded-full cursor-pointer transition-colors duration-300"
                :class="isOn ? 'bg-green-500' : 'bg-gray-300'"
              >
                <span
                  class="inline-block w-5 h-5 transform bg-white rounded-full shadow transition-transform duration-300"
                  :class="isOn ? 'translate-x-5' : 'translate-x-0'"
                ></span>
              </div>
              <div class="text-gray-400">On</div>
              <button
                class="px-3 py-1 border border-gray  rounded-[6px] text-sm hover:bg-gray-50 flex gap-3"
              >
                Roll Back<img
                  src="/assets/images/back.png"
                  alt=""
                  class="w-auto"
                />
              </button>
            </div>
          </div>

          <!-- Tabs -->
          <div class=" rounded-[8px w-full">
            <!-- Tabs -->
            <div class="flex bg-[#F5F7FA] p-1 rounded-[8px] overflow-hidden mb-4">
              <button
                class="w-1/2 py-2 text-center text-sm  rounded-[8px] font-medium transition-all"
                :class="
                  activeTab === 'details'
                    ? 'bg-white text-gray-900 shadow'
                    : 'text-gray-500'
                "
                @click="activeTab = 'details'"
              >
                Details
              </button>
              <button
                class="w-1/2 py-2 text-center text-sm  rounded-[8px] font-medium transition-all"
                :class="
                  activeTab === 'settings'
                    ? 'bg-white text-gray-900 shadow'
                    : 'text-gray-500'
                "
                @click="activeTab = 'settings'"
              >
                Settings
              </button>
            </div>
          </div>

          <!-- Tab Content -->
          <div>
            <div v-if="activeTab === 'details'">
              <div class="">
                <div class="">
                  <UsageBarChart />
                </div>
                <div class="flex justify-between mt-4">
                  <div class="w-75">
                    <p class="semibold">KILL</p>
                    <p class="text-gray-400 text-sm">
                      Lorem ipsum dolor sit amet consectetur adipisicing elit.
                      Laboriosam modi hic, repellendus ratione
                    </p>
                  </div>
                  <div class="w-50">
                    <button
                      class="mt-2 inline-flex items-center gap-2 bg-red-100 text-red-600 text-sm px-4 py-2 rounded-[8px] hover:bg-gray-100 whitespace-nowrap"
                    >
                      Kill Flag
                    </button>
                  </div>
                </div>
                 <div class="flex justify-between mt-4">
                  <div class="w-75">
                    <p class="semibold">Clone The Flag</p>
                    <p class="text-gray-400 text-sm">
                     Cloning the flag will copy its targeting configuration and on/off state for all environments. Experiment information such as iterations and metrics will not be copied over.
                    </p>
                  </div>
                  <div class="w-50">
                    <button
                      class="mt-2 inline-flex items-center gap-2 bg-white border-gray rounded-[8px] text-black text-sm px-4 py-2 rounded hover:bg-gray-100 whitespace-nowrap"
                    >
                      Clone this flag
                    </button>
                  </div>
                </div>
                 <div class="flex justify-between mt-4">
                  <div class="w-75">
                    <p class="semibold">Archive flag</p>
                    <p class="text-gray-400 text-sm">
                      This flag will be archived across all environments and will only appear in your list when filtered for.
                    </p>
                  </div>
                  <div class="w-50">
                   <button
                      class="mt-2 inline-flex items-center gap-2 bg-white border-gray rounded-[8px] text-red-600 text-sm px-4 py-2 rounded hover:bg-gray-100 whitespace-nowrap"
                    >
                      Archive 
                    </button>
                  </div>
                </div>
              </div>
            </div>
            <div v-else-if="activeTab === 'settings'">
              <div class="">
                <Setting/>
              </div>
            </div>
          </div>
        </div>
      </div>

      <!-- Column 2: 4/12 -->
      <div class="w-full md:w-4/12 px-2 mt-4 md:mt-0">
        <KeyDetail />
      </div>
    </div>
  </div>
</template>
