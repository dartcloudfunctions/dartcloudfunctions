<!-- components/TotalFunctionCard.vue -->
<template>
    <div class="bg-white p-6 rounded-xl shadow-lg">
        <div class="flex justify-between items-center mb-4">
            <h2 class="text-xl font-bold">{{ title }}</h2>
            <div class="flex items-center space-x-2">
                <select class="border border-gray-300 px-3 py-1 rounded-lg text-sm appearance-none">
                    <slot name="select"></slot>
                </select>
                <span class="border border-gray-300 px-3 py-1 rounded-lg text-sm">
                    <slot name="date"></slot>
                </span>
                <span class="bg-green-100 text-green-600 px-3 py-1 rounded-full text-xs font-medium">
                    <slot name="status"></slot>
                </span>
            </div>
        </div>

        <div class="text-4xl font-bold">
            <slot name="total"></slot>
            <span class="text-green-600 text-base font-medium">
                <slot name="percent"></slot>
            </span>
            <span class="text-sm font-normal text-gray-500">
                <slot name="vs"></slot>
            </span>
        </div>

        <div class="h-64 mt-4 bg-gray-50 rounded-lg flex items-center justify-center text-gray-400 relative">
            <slot name="chart">[Chart Library/Graph will be rendered here]</slot>
            <slot name="featureFlag"></slot>
        </div>
    </div>
</template>

<script setup>
defineProps({
    title: String
})
</script>
