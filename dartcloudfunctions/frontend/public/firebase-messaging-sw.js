/* eslint-disable no-undef */

importScripts('https://www.gstatic.com/firebasejs/12.2.1/firebase-app-compat.js')
importScripts('https://www.gstatic.com/firebasejs/12.2.1/firebase-messaging-compat.js')

const firebaseConfig = {
  apiKey: 'AIzaSyBlazMx7qCUyo1Tle7o5b7zn-GWXYSZ3io',
  authDomain: 'dartcloudfunctions-prod.firebaseapp.com',
  projectId: 'dartcloudfunctions-prod',
  storageBucket: 'dartcloudfunctions-prod.firebasestorage.app',
  messagingSenderId: '89272998512',
  appId: '1:89272998512:web:b35918adc07df388b072b5',
  measurementId: 'G-XVGFB42MQ8',
}

firebase.initializeApp(firebaseConfig)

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
