<script setup>
import { Line } from 'vue-chartjs'
import {
    Chart as ChartJS,
    LineElement,
    CategoryScale,
    LinearScale,
    PointElement,
    Tooltip,
    Legend,
    Filler,
} from 'chart.js'

ChartJS.register(LineElement, CategoryScale, LinearScale, PointElement, Tooltip, Legend, Filler)

defineProps({
    chartData: { type: Object, required: true },
    chartOptions: { type: Object, required: true },
})
</script>

<template>
    <Line :data="chartData" :options="chartOptions" />
</template>
