export default defineNuxtRouteMiddleware((to) => {
  if (import.meta.server) {
    return
  }//

  const token = useCookie('auth_token')
  const { hydrateSession } = useAdminSession()
  const session = hydrateSession()

  const isAuthRoute = to.path === '/' || to.path.startsWith('/auth')
  const isAuthenticated = Boolean(token.value && session?.user?.email)

  if (!isAuthenticated && !isAuthRoute) {
    return navigateTo('/auth/login')
  }

  if (isAuthenticated && isAuthRoute) {
    return navigateTo('/admin')
  }

  if (session?.user?.role === 'viewer' && to.path !== '/admin') {
    return navigateTo('/admin')
  }
})
