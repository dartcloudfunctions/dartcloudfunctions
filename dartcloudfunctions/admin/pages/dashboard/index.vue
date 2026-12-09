<script setup lang="ts">
import DonutChart from "~/components/admin/dashboard/donutchart.vue";
import CharctChart from "~/components/admin/dashboard/charctchart.vue";
import { ref } from "vue";

const isOn = ref(false);

function toggle() {
  isOn.value = !isOn.value;
  
}
const dropdownOpen = ref(false);

function toggleDropdown() {
  dropdownOpen.value = !dropdownOpen.value;
}
definePageMeta({
  layout: "admin",
});
</script>

<template>

  <div class=" bg-white p-3 rounded-[8px] w-full relative mt-4">
    <div class="min-h-screen p-6">

      <div class="flex items-center justify-between mb-6">
        <div>
          <h1 class="text-2xl font-semibold">Users Overview</h1>
          <p class="text-md text-[#666666]">
            Break down lengthy texts into concise summaries to grasp.
          </p>
        </div>
        <div class="items-center flex justify-center gap-3">
          <div class="">
            <img src="/assets/images/warning.png" alt="" class="w-auto" />
          </div>
          <p class="text-sm text-[#525866]">Last Updated a minute ago</p>
        </div>
      </div>
      <div class="grid grid-cols-3 gap-4">
        <div class="rounded-[8px]">
          <div class="relative">
            <div class="absolute p-3 w-full">
              <div class="flex justify-between w-full">
                <div class="flex gap-3">
                  <div class="bg-[#FFFFFF] p-3 rounded-[12px]">
                    <img src="/assets/images/users.png" alt="" class="w-full" />
                  </div>
                  <div class="flex items-center text-white">Total Users</div>
                </div>
                <div class="">
                  <img src="/assets/images/dots.png" alt="" class="w-full" />
                </div>
              </div>
              <div class="flex gap-3 mt-4">
                <div class="text-white text-lg">2,200</div>
                <div class="text-[#E0FAEC] text-sm mt-1 flex">
                  <img
                    src="/assets/images/up.png"
                    alt=""
                    class="h-3 w-3 mt-1"
                  />12%
                </div>
              </div>
              <div class="text-white text-sm mt-4">Vs 400 last month</div>
            </div>
            <img src="/assets/images/framdash.png" alt="" class="w-full" />
          </div>
        </div>
        <div class="bg-white p-3 rounded-[8px] border">
          <div class="w-full">
            <div class="flex justify-between w-full">
              <div class="flex gap-3">
                <div class="bg-[#F5F7FA] p-3 rounded-[12px]">
                  <img src="/assets/images/user.png" alt="" class="w-full" />
                </div>
                <div class="flex items-center">Active Users</div>
              </div>
              <div class="">
                <img src="/assets/images/blackdots.png" alt="" class="w-full" />
              </div>
            </div>
            <div class="flex gap-3 mt-4">
              <div class="text-lg">1,222</div>
              <div class="text-[#009934] text-sm mt-1 flex">
                <img
                  src="/assets/images/greenup.png"
                  alt=""
                  class="h-3 w-3 mt-1"
                />12%
              </div>
            </div>
            <div class="text-sm mt-4 text-gray-400">Vs 400 last month</div>
          </div>
        </div>
        <div class="bg-white p-3 rounded-[8px] border">
          <div class="w-full">
            <div class="flex justify-between w-full">
              <div class="flex gap-3">
                <div class="bg-[#F5F7FA] p-3 rounded-[12px]">
                  <img src="/assets/images/admin.png" alt="" class="w-full" />
                </div>
                <div class="flex items-center">Admins</div>
              </div>
              <div class="">
                <img src="/assets/images/blackdots.png" alt="" class="w-full" />
              </div>
            </div>
            <div class="flex gap-3 mt-4">
              <div class="text-lg">12</div>
              <div class="text-[#009934] text-sm mt-1 flex">
                <img
                  src="/assets/images/greenup.png"
                  alt=""
                  class="h-3 w-3 mt-1"
                />12%
              </div>
            </div>
            <div class="text-sm mt-4 text-gray-400">Vs 400 last month</div>
          </div>
        </div>
      </div>
      <div class="grid grid-cols-12 gap-4 mt-4">
        <div class="col-span-12 lg:col-span-3 ">
        <DonutChart />
        </div>
        <div class="col-span-12 lg:col-span-9 ">
         <div class="">
            <CharctChart />
         </div>
        </div>
      </div>
      <div class="mt-4 bg-white p-4 rounded-[16px]">
      <div class="flex items-center justify-between mb-4">
        <div class=""> <h2 class="text-lg  strong-blue">Flags List</h2><p class="text-gray-400 text-sm">View all your clients information.</p></div>
       

        <div class="flex items-center gap-2">
          
          <div class="relative">
            <input
              type="text"
              placeholder="Search..."
              class="pl-10 pr-3 py-2 border border-gray border-radius8 focus:outline-none focus:ring-2 focus:ring-blue-500 focus:border-blue-500"
            />
            <span class="absolute left-3 top-2.5 text-gray-400">
              <img src="/assets/images/search.png" alt="" class="w-auto" />
            </span>
            <span
              class="absolute right-2 top-2.5 text-xs text-gray-500 bg-gray-100 px-1.5 py-0.5 rounded"
            >
              ⌘1
            </span>
          </div>

         
          <button
            class="flex items-center gap-1 px-3 py-2 border border-gray border-radius8 text-gray-600 hover:bg-gray-100"
          >
            <img src="/assets/images/filter.png" alt="" class="w-auto" />
            <span>Filter</span>
          </button>

        
          <div class="relative">
            <button
              @click="showSort = !showSort"
              class="flex items-center gap-1 px-3 py-2 border border-gray border-radius8 text-gray-600 hover:bg-gray-100"
            >
              <img src="/assets/images/sort.png" alt="" class="w-auto" />
              <span>Sort by</span>
              <svg
                xmlns="http://www.w3.org/2000/svg"
                class="h-4 w-4 ml-2 text-gray-400"
                fill="none"
                viewBox="0 0 24 24"
                stroke="currentColor"
              >
                <path
                  stroke-linecap="round"
                  stroke-linejoin="round"
                  stroke-width="2"
                  d="M19 9l-7 7-7-7"
                />
              </svg>
            </button>
            <div
              v-if="showSort"
              class="absolute mt-1 right-0 w-32 bg-white border border-gray border-radius8 z-10"
            >
              <ul>
                <li
                  class="px-4 py-2 hover:bg-gray-100 cursor-pointer text-gray-600"
                >
                  Newest
                </li>
                <li
                  class="px-4 py-2 hover:bg-gray-100 cursor-pointer text-gray-600"
                >
                  Oldest
                </li>
                <li
                  class="px-4 py-2 hover:bg-gray-100 cursor-pointer text-gray-600"
                >
                  Name
                </li>
              </ul>
            </div>
          </div>
        </div>
      </div>

      <div class="space-y-4">
        <div
          class="bg-[#F8F8F8] p-4 rounded-lg shadow divide-y divide-gray-300"
        >
          <div class="">
            <div class="flex items-center justify-between">
              <div class="">
                <h3 class="">Enable-New-Ui</h3>
                <p class="text-sm text-gray-500">
                  Gates the new onboarding experience.
                </p>
              </div>
              <div class="relative inline-block text-left">
               
                <button
                  @click="toggleDropdown"
                  class="p-2 rounded-full hover:bg-gray-200"
                >
                  <svg
                    class="w-5 h-5 text-gray-600"
                    fill="currentColor"
                    viewBox="0 0 20 20"
                  >
                    <path
                      d="M6 10a2 2 0 11-4 0 2 2 0 014 0zm6 0a2 2 0 11-4 0 2 2 0 014 0zm6 0a2 2 0 11-4 0 2 2 0 014 0z"
                    />
                  </svg>
                </button>

            
                <div
                  v-if="dropdownOpen"
                  class="absolute right-0 mt-2 w-48 bg-white border flex justify-center border-gray-200 rounded-md shadow-md z-50"
                >
                  <ul class="py-2 text-sm text-gray-700 space-y-1">
                   
                    <li>
                      <button
                        class="flex items-center w-full px-4 gap-3 py-2 hover:bg-gray-100"
                      >
                        <img
                          src="/assets/images/edit.png"
                          alt=""
                          class="w-auto"
                        />
                        Edit Flag
                      </button>
                    </li>

                    
                    <li>
                      <button
                        class="flex items-center w-full px-4 gap-3 py-2 hover:bg-gray-100"
                      >
                        <img
                          src="/assets/images/switch.png"
                          alt=""
                          class="w-auto"
                        />
                        Kill Switch
                      </button>
                    </li>

                    
                    <li>
                      <button
                        class="flex items-center w-full px-4 gap-3 py-2 text-red-600 hover:bg-red-50"
                      >
                        <img
                          src="/assets/images/delete.png"
                          alt=""
                          class="w-auto"
                        />
                        Delete Flag
                      </button>
                    </li>
                  </ul>
                </div>
              </div>
            </div>
            <div class="flex items-center justify-between mb-2 mt-4">
              <p class="text-sm text-gray-500">Targeting: All users</p>
              <div
                class="relative inline-flex items-center h-5 w-10 rounded-full cursor-pointer transition-colors duration-300"
                :class="isOn ? 'bg-green-500' : 'bg-red-500'"
                @click="toggle"
              >
                <div
                  class="h-5 w-5 bg-white rounded-full shadow transform transition-transform duration-300"
                  :class="isOn ? 'translate-x-5' : 'translate-x-0'"
                ></div>
              </div>
            </div>
          </div>

          <div class="flex items-center justify-between">
            <p class="text-xs text-gray-400 mt-2">
              Created at :<span class="ml-1 strong-blue-text text-[14px] font-semibol">December 30, 2025</span> 
            </p>
            <button
              class="mt-2 inline-flex items-center gap-2 bg-white strong-blue-text text-sm px-4 py-2  border border-gray border-radius8 hover:bg-gray-100"
            >
              <img src="/assets/images/copy.png" alt="" class="w-auto" />

              
              enable-new-ui
            </button>
          </div>
        </div>
      </div>
    </div>
    </div>
  </div>
</template>
