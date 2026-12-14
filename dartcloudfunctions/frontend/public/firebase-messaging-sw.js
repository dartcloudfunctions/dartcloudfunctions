/* eslint-disable no-undef */

// Reject stale registrations on local, preview and unrelated hosts before loading any SDK.
if (self.location.origin !== 'https://app.dartcloudfunctions.com') {
  throw new Error('Push is disabled on this origin.')
}

importScripts('https://www.gstatic.com/firebasejs/12.2.1/firebase-app-compat.js')
importScripts('https://www.gstatic.com/firebasejs/12.2.1/firebase-messaging-compat.js')

importScripts('/firebase-messaging-config.js')

const messaging = firebase.messaging()

messaging.onBackgroundMessage((payload) => {
  const title = payload?.notification?.title || payload?.data?.title || 'Notification'
  const body = payload?.notification?.body || payload?.data?.body || ''
  const icon = payload?.notification?.icon || '/icons/notification.svg'
  const data = payload?.data || {}

  self.registration.showNotification(title, {
    body,
    icon,
    data,
  })
})

self.addEventListener('notificationclick', (event) => {
  event.notification.close()

  const deepLink =
    event?.notification?.data?.deepLink ||
    event?.notification?.data?.link ||
    '/'

  event.waitUntil(
    self.clients
      .matchAll({ type: 'window', includeUncontrolled: true })
      .then((clientList) => {
        for (const client of clientList) {
          if ('focus' in client) {
            client.navigate(deepLink)
            return client.focus()
          }
        }
        if (self.clients.openWindow) return self.clients.openWindow(deepLink)
        return null
      }),
  )
})
