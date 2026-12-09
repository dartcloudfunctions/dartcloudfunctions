<script setup>
// 🧩 Imports
import DoughnutChart from '../charts/DoughnutChart.vue'
import LineChart from '../charts/LineChart.vue'
import CardOverview from '../enterprise/CardOverview.vue'
import FunctionCard from '../enterprise/FunctionCard.vue'
import FunctionListTable from '../enterprise/FunctionListTable.vue'
import TotalFunctionCard from '../enterprise/TotalFunctionCard.vue'
import { useEntHome } from '../../composables/useEntHome'
import { ref, onMounted, computed } from "vue";
import { getAuth, onAuthStateChanged } from "firebase/auth";
import adminApi from "@/services/adminApi";
import totalUserIcon from '@/assets/icons/TotalUser.png'
import activeUsersIcon from '@/assets/icons/ActiveUsers.png'
import adminIcon from '@/assets/icons/Admin.png'



// 🧠 Using composable
const {
  currentProject,
  pageSize,
  paginatedFunctions,
  toggleDropdown,
  menuOptions,
  selectAction
} = useEntHome()

const loading = ref(true);
const error = ref(null);
const dashboardStats = ref(null);


const totalFunctions = computed(() => {
  return dashboardStats.value?.functions?.total || 0
})

const healthyFunctions = computed(() => {
  return dashboardStats.value?.functions?.healthy || 0
})

const unhealthyFunctions = computed(() => {
  return dashboardStats.value?.functions?.unhealthy || 0
})

const activePercent = computed(() => {
  if (!totalFunctions.value) return 0
  return ((healthyFunctions.value / totalFunctions.value) * 100).toFixed(2)
})



// ==================== Doughnut Chart Data ====================

const doughnutChartData = {
  labels: ['Active Function', 'Inactive Function'],
  datasets: [
    {
      data: [3307, 820],
      backgroundColor: ['#4F46E5', '#93C5FD'],
      hoverOffset: 4,
      borderWidth: 0
    }
  ]
}

const doughnutChartOptions = {
  responsive: true,
  maintainAspectRatio: false,
  cutout: '80%',
  plugins: {
    legend: { display: false },
    tooltip: { enabled: true }
  }
}

// ==================== Line Chart Data ====================
const chartLabels = ['Oct 16', 'Oct 17', 'Oct 18', 'Oct 19', 'Oct 20', 'Oct 21', 'Oct 22']
const chartValues = [2800, 3500, 3100, 2900, 4200, 3900, 3600]
const peakValue = Math.max(...chartValues)

const lineChartData = {
  labels: chartLabels,
  datasets: [
    {
      label: 'Feature Flags',
      data: chartValues,
      borderColor: '#6366F1',
      backgroundColor: ctx => {
        const g = ctx.chart.ctx.createLinearGradient(0, 0, 0, 300)
        g.addColorStop(0, 'rgba(99, 102, 241, 0.25)')
        g.addColorStop(1, 'rgba(99, 102, 241, 0)')
        return g
      },
      fill: true,
      tension: 0.4,
      borderWidth: 2,
      pointRadius: 4,
      pointHoverRadius: 7,
      pointBackgroundColor: '#6366F1',
      pointBorderColor: '#fff',
      pointHoverBorderWidth: 3
    }
  ]
}

const lineChartOptions = {
  responsive: true,
  maintainAspectRatio: false,
  plugins: {
    legend: {
      display: true,
      position: 'top',
      labels: {
        usePointStyle: true,
        pointStyle: 'circle',
        color: '#6B7280',
        font: { size: 12, weight: 500 }
      }
    },
    tooltip: {
      enabled: true,
      backgroundColor: '#111827',
      titleColor: '#fff',
      bodyColor: '#fff',
      padding: 10,
      callbacks: {
        label: ctx => `${ctx.parsed.y.toLocaleString()} feature flags`
      }
    }
  },
  scales: {
    y: {
      display: true,
      grid: { color: '#F3F4F6', drawBorder: false },
      ticks: {
        color: '#9CA3AF',
        callback: v => `$${v / 1000}k`
      }
    },
    x: {
      grid: { display: false },
      ticks: { color: '#9CA3AF' }
    }
  }
}

//  Fetch Dashboard Stats on Mount
const fetchDashboardStats = async () => {
  try {
    loading.value = true;
    const res = await adminApi.get(
      "/api/v1/admin/dashboard/stats"
    );
    dashboardStats.value = res.data.data;
  } catch (err) {
    error.value =
      err.response?.data?.message ||
      "Failed to load dashboard statistics";
  } finally {
    loading.value = false;
  }
};

onMounted(() => {
  const auth = getAuth();

  onAuthStateChanged(auth, (user) => {
    if (user) {
      fetchDashboardStats(); // ✅ only call AFTER auth ready
    }
  });
});


console.log(dashboardStats.value);

</script>

<template>

    <div class="mt-[100px] bg-gray-50 rounded-lg pb-6 min-h-screen max-w-full">
      <!-- ===== Header Section ===== -->
      <div class="mb-4 text-gray-600">
        <div class="flex justify-between items-center">
          <h2 class="font-semibold text-[28px]">Users Overview</h2>

          <span class="flex items-center text-yellow-500 text-md">
            <svg class="w-4 h-4 mr-1" fill="currentColor" viewBox="0 0 20 20">
              <path
                d="M10 2a8 8 0 100 16 8 8 0 000-16zm1 12h-2V7h2v7zM10 5a1 1 0 100 2 1 1 0 000-2z"
              ></path>
            </svg>
            Last Updated a minute ago
          </span>
        </div>
        <p class="text-md text-gray-500 mt-1">
          Break down lengthy texts into concise summaries to grasp.
        </p>
      </div>

      <!-- ===== Summary Cards ===== -->
      <div class="grid grid-cols-1 md:grid-cols-3 gap-6 mb-8">
        <CardOverview
          title="Total Users"
          :value="dashboardStats?.users?.total ?? '--'"
          cardBgClass="bg-[#42489E] text-white"
          :iconUrl="totalUserIcon"
        />

        <CardOverview
          title="Active Users"
          :value="dashboardStats?.users?.active ?? '--'"
          cardBgClass="bg-white text-gray-700"
          :iconUrl="activeUsersIcon"
        />  


        <CardOverview
          title="Admins"
          :value="dashboardStats?.users?.admins ?? '--'"
          cardBgClass="bg-white text-gray-700"
          :iconUrl="adminIcon"
        />
      </div>


      <!-- ===== Charts Section ===== -->
      <div class="grid grid-cols-1 md:grid-cols-12 gap-6 mb-8 items-stretch">
        <!-- Left: Doughnut Chart Card -->
        <div class="md:col-span-3 flex">
          <FunctionCard
            title="Function Overview"
            :totalFlags="totalFunctions"
            :activePercent="activePercent"
            :details="[
              { label: 'Active Function', percent: activePercent + '%', color: 'bg-[#4F46E5]' },
              { label: 'Inactive Function', percent: (100 - activePercent).toFixed(2) + '%', color: 'bg-[#93C5FD]' }
            ]"
          >

            <template #chart>
              <DoughnutChart
                :chart-data="doughnutChartData"
                :chart-options="doughnutChartOptions"
              />
            </template>
          </FunctionCard>
        </div>

        <!-- Right: Line Chart Card -->
        <div class="md:col-span-9 flex">
          <TotalFunctionCard class="flex-1" title="Total Function">
            <template #select>Last 7 days</template>
            <template #date>Oct 16 - Oct 22 2025</template>
            <template #status>Active</template>
            <template #total>{{ totalFunctions.toLocaleString() }}</template>
            <!-- <template #percent>+12%</template> -->
            <!-- <template #vs>vs last Week</template> -->

            <template #chart>
              <div class="w-full h-[300px] mt-4 -mx-6">
                <LineChart
                  :chart-data="lineChartData"
                  :chart-options="lineChartOptions"
                />
              </div>
            </template>
          </TotalFunctionCard>
        </div>
      </div>

      <!-- ===== Table Section ===== -->
      <FunctionListTable
        :functions="paginatedFunctions"
        :menuOptions="menuOptions"
        :selectAction="selectAction"
      />

    </div>
</template>
