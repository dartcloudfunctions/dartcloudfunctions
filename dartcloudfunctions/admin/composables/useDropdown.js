// src/composables/useDropdownMenu.js
import { ref, shallowRef } from 'vue'
import EntSchedules from '../components/enterprise/EntSchedules.vue'
import EntLogs from '../components/enterprise/EntLogs.vue'
import FuncDetails from '../components/enterprise/actions/FuncDetails.vue'

export function useDropdownMenu() {
  const showDropdown = ref(null)
  const activeComponent = shallowRef(null)

  const menuOptions = [
    { label: 'Schedules', action: 'Schedules', component: EntSchedules },
    { label: 'Logs', action: 'Logs', component: EntLogs },
    { label: 'Redeploy function', action: 'Redeploy' },
    { label: 'Undeploy function', action: 'Undeploy' },
    { label: 'Function Details', action: 'Details', component: FuncDetails },
  ]

  const toggleDropdown = (id) => {
    showDropdown.value = showDropdown.value === id ? null : id
  }

  const selectAction = (action) => {
    const menu = menuOptions.find((m) => m.action === action)
    if (menu?.component) activeComponent.value = menu.component
    showDropdown.value = null
  }

  return {
    showDropdown,
    menuOptions,
    activeComponent,
    toggleDropdown,
    selectAction,
  }
}
