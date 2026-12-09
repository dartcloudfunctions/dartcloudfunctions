<template>
    <div :class="['p-6 rounded-xl shadow-lg flex flex-col', cardBgClass]">
        <div class="flex items-center space-x-3">
            <!-- Image icon -->
            <span v-if="iconUrl" class="w-12 h-12 flex-shrink-0">
                <img :src="iconUrl" alt="icon" class="w-full h-full object-cover" />
            </span>
            <!-- Fallback to slot if no image provided -->
            <span v-else :class="['p-3 rounded-xl', iconBgClass]">
                <slot name="icon"></slot>
            </span>

            <span class="font-semibold text-lg">{{ title }}</span>
        </div>

        <div class="flex items-center space-x-4 mt-4">
            <div class="text-4xl font-bold">{{ value }}</div>
            <span :class="[changeColor, 'font-medium']">{{ change }}</span>
        </div>


        <div class="flex items-center mt-1 text-md" v-if="change">
            <span class=" text-gray-300" v-if="changeText">{{ changeText }}</span>
        </div>
    </div>
</template>

<script setup>
defineProps({
    title: String,
    value: [String, Number],
    change: String,
    changeText: String,
    cardBgClass: { type: String, default: 'bg-white text-gray-700' },
    iconBgClass: { type: String, default: 'bg-gray-100' },
    changeColor: { type: String, default: 'text-green-600' },
    iconUrl: String, // <-- new prop for image
})
//
</script>
