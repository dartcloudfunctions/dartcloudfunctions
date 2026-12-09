// src/composables/usePagination.js
import { ref, computed } from 'vue'

export function usePagination(items = [], pageSize = 7) {
  const currentPage = ref(1)
  const totalPages = computed(() =>
    items.length ? Math.ceil(items.length / pageSize) : 1
  )

  const paginatedItems = computed(() => {
    const start = (currentPage.value - 1) * pageSize
    return items.slice(start, start + pageSize)
  })

  const firstPage = () => (currentPage.value = 1)
  const prevPage = () => (currentPage.value = Math.max(1, currentPage.value - 1))
  const nextPage = () => (currentPage.value = Math.min(totalPages.value, currentPage.value + 1))
  const lastPage = () => (currentPage.value = totalPages.value)

  return {
    currentPage,
    totalPages,
    paginatedItems,
    firstPage,
    prevPage,
    nextPage,
    lastPage,
  }
}
