import { defineNuxtPlugin } from 'nuxt/app'

const canonicalAdminHost = 'manage-ops.dartcloudfunctions.com'
const legacyAdminHosts = new Set([
  'dartcloudfunctions-admin.web.app',
  'dartcloudfunctions-admin.firebaseapp.com',
])

export default defineNuxtPlugin(() => {
  const currentHost = window.location.hostname.toLowerCase()

  if (!legacyAdminHosts.has(currentHost)) {
    return
  }

  const target = new URL(window.location.href)
  target.protocol = 'https:'
  target.host = canonicalAdminHost
  window.location.replace(target.toString())
})
