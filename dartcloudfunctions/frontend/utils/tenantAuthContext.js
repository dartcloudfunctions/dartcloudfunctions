export const getPreferredTenantId = () => {
  if (typeof window === 'undefined') return ''

  const storedActiveTenantId = globalThis.localStorage
    .getItem('activeTenantId')
    ?.trim()

  if (storedActiveTenantId) return storedActiveTenantId

  try {
    const context = JSON.parse(
      globalThis.localStorage.getItem('backendAuthContext') || '{}',
    )
    return (
      context.active_tenant_id?.toString().trim() ||
      context.activeTenantId?.toString().trim() ||
      ''
    )
  } catch (_) {
    return ''
  }
}
