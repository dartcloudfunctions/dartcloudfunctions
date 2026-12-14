import { defineNuxtConfig } from "nuxt/config";

// nuxt.config.ts
export default defineNuxtConfig({
  compatibilityDate: '2026-04-01',
  buildDir: 'nuxt-build',
  routeRules: {
    '/**': {
      headers: {
        'Cross-Origin-Opener-Policy': 'same-origin-allow-popups',
      },
    },
  },
  devServer: {
    host: '127.0.0.1',
    port: 5000,
  },
  runtimeConfig: {
    public: {
      suiteEnabled: process.env.NUXT_PUBLIC_SUITE_ENABLED || 'false',
      suiteFirebaseApiKey: process.env.NUXT_PUBLIC_SUITE_FIREBASE_API_KEY || '',
      suiteFirebaseAuthDomain: process.env.NUXT_PUBLIC_SUITE_FIREBASE_AUTH_DOMAIN || '',
      suiteFirebaseProjectId: process.env.NUXT_PUBLIC_SUITE_FIREBASE_PROJECT_ID || '',
      suiteFirebaseAppId: process.env.NUXT_PUBLIC_SUITE_FIREBASE_APP_ID || '',
      apiBaseUrl:
        process.env.NUXT_PUBLIC_API_BASE_URL || '',
      deploymentApiBaseUrl:
        process.env.NUXT_PUBLIC_DEPLOYMENT_API_BASE_URL || '',
      firebaseApiKey:
        process.env.NUXT_PUBLIC_FIREBASE_API_KEY || '',
      firebaseAuthDomain:
        process.env.NUXT_PUBLIC_FIREBASE_AUTH_DOMAIN || '',
      firebaseProjectId:
        process.env.NUXT_PUBLIC_FIREBASE_PROJECT_ID || '',
      firebaseStorageBucket:
        process.env.NUXT_PUBLIC_FIREBASE_STORAGE_BUCKET || '',
      firebaseMessagingSenderId:
        process.env.NUXT_PUBLIC_FIREBASE_MESSAGING_SENDER_ID || '',
      firebaseAppId:
        process.env.NUXT_PUBLIC_FIREBASE_APP_ID || '',
      firebaseMeasurementId:
        process.env.NUXT_PUBLIC_FIREBASE_MEASUREMENT_ID || '',
      firebaseVapidKey:
        process.env.NUXT_PUBLIC_FIREBASE_VAPID_KEY || '',
      dartCodeAiAppUrl:
        process.env.NUXT_PUBLIC_DARTCODEAI_APP_URL ||
        'https://app.dartcodeai.com',
      dartCodeAiApiBaseUrl:
        process.env.NUXT_PUBLIC_DARTCODEAI_API_BASE_URL || '',
      routeProtectionHosts:
        process.env.NUXT_PUBLIC_ROUTE_PROTECTION_HOSTS ||
        'app.dartcloudfunctions.com,dartcloudfunctions-prod.web.app,dartcloudfunctions-prod--*.web.app',
    },
  },
  ssr: false,             // disable server-side rendering
  modules: ['@nuxtjs/tailwindcss'], 
  css: ['~/assets/main.css',
        'vue3-toastify/dist/index.css'
  ],
  nitro: {
    prerender: { routes: ['/firebase-messaging-config.js'] },
    preset: 'static',     // tells Nuxt to output a static site for Firebase hosting
  },
})
