<!-- components/FunctionCard.vue -->
<template>
    <div class="bg-white p-6 rounded-xl shadow-lg">
        <h2 class="text-xl font-bold mb-4">{{ title }}</h2>
        <div class="flex flex-col items-center">
            <div class="w-48 h-48 rounded-full bg-gray-200 flex items-center justify-center text-center relative"
                :style="{ backgroundImage: `conic-gradient(${activeColor} 0% ${activePercent}%, ${inactiveColor} ${activePercent}% 100%)` }">
                <div class="w-32 h-32 rounded-full bg-white absolute"></div>
                <div class="relative">
                    <div class="text-sm text-gray-500">Total Flags</div>
                    <div class="text-2xl font-bold">{{ totalFlags }}</div>
                </div>
            </div>

            <div class="mt-6 space-y-2 w-full px-4">
                <div class="flex items-center" v-for="item in details" :key="item.label">
                    <span :class="['w-3 h-3 rounded-full', item.color]"></span>
                    <span class="ml-2 text-gray-700">{{ item.label }}</span>
                    <span class="ml-auto font-semibold">{{ item.percent }}</span>
                </div>
            </div>
        </div>
        <button class="w-full mt-6 py-2 border border-gray-300 rounded-lg text-gray-700 hover:bg-gray-100">Refresh
            Data</button>
    </div>
</template>

<script setup>
defineProps({
    title: String,
    totalFlags: Number,
    activePercent: Number,
    activeColor: { type: String, default: '#42489E' },
    inactiveColor: { type: String, default: '#a0aec0' },
    details: { type: Array, default: () => [] }
})
</script>
