export default defineNuxtConfig({
  devServer: {
    host: 'localhost',
    port: 3000,
  },
  compatibilityDate: '2026-01-09',
  ssr: false,
  runtimeConfig: {
    public: {
      apiBaseUrl:
        process.env.NUXT_PUBLIC_API_BASE_URL || '',
      firebaseApiKey:
        process.env.NUXT_PUBLIC_FIREBASE_API_KEY ||
        'AIzaSyCFBvyR_yOifkM2rZh6DrEfhVK7SkQAPKA',
      firebaseAuthDomain:
        process.env.NUXT_PUBLIC_FIREBASE_AUTH_DOMAIN ||
        'dartcloudfunctions-prod.firebaseapp.com',
      firebaseProjectId:
        process.env.NUXT_PUBLIC_FIREBASE_PROJECT_ID ||
        'dartcloudfunctions-prod',
      firebaseStorageBucket:
        process.env.NUXT_PUBLIC_FIREBASE_STORAGE_BUCKET ||
        'dartcloudfunctions-prod.firebasestorage.app',
      firebaseMessagingSenderId:
        process.env.NUXT_PUBLIC_FIREBASE_MESSAGING_SENDER_ID ||
        '89272998512',
      firebaseAppId:
        process.env.NUXT_PUBLIC_FIREBASE_APP_ID ||
        '1:89272998512:web:b35918adc07df388b072b5',
      firebaseMeasurementId:
        process.env.NUXT_PUBLIC_FIREBASE_MEASUREMENT_ID ||
        'G-XVGFB42MQ8',
      adminIdentityProviderType:
        process.env.NUXT_PUBLIC_ADMIN_IDENTITY_PROVIDER_TYPE || 'oidc',
      adminIdentityProviderId:
        process.env.NUXT_PUBLIC_ADMIN_IDENTITY_PROVIDER_ID ||
        'dartcloudfunctions-admin',
    }
  },
  devtools: { enabled: process.env.NUXT_DEVTOOLS_ENABLED !== 'false' },
  css: [
    '~/assets/css/tailwind.css'
  ],
  modules: [
    '@nuxt/content',
    '@nuxt/eslint',
    '@nuxt/icon',
    '@nuxt/image',
    '@nuxt/scripts',
    '@nuxtjs/tailwindcss'
  ],
})
