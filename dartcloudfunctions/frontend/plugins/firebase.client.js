import { defineNuxtPlugin, useRuntimeConfig } from 'nuxt/app'
import { getApps, initializeApp } from 'firebase/app'
import {
  getAuth,
  GoogleAuthProvider,
  GithubAuthProvider,
  OAuthProvider
} from 'firebase/auth'

// 🔥 Fallback config (always safe)
const FALLBACK_FIREBASE_CONFIG = {
  apiKey: 'AIzaSyCFBvyR_yOifkM2rZh6DrEfhVK7SkQAPKA', // dev key
  authDomain: 'dartcloudfunctions-prod.firebaseapp.com',
  projectId: 'dartcloudfunctions-prod',
  storageBucket: 'dartcloudfunctions-prod.firebasestorage.app',
  messagingSenderId: '89272998512',
  appId: '1:89272998512:web:b35918adc07df388b072b5',
  measurementId: 'G-XVGFB42MQ8',
}

const hasFirebaseConfig = (config) =>
  Boolean(
    config?.apiKey &&
    config?.authDomain &&
    config?.projectId &&
    config?.appId
  )

export default defineNuxtPlugin(() => {
  const runtimeConfig = useRuntimeConfig()

  // 🔥 STEP 1: Domain-based switching (YOUR REQUIREMENT)
  const isProdDomain =
    process.client &&
    window.location.hostname === 'app.dartcloudfunctions.com'

  // 🔥 STEP 2: Runtime config (if available)
  const runtimeFirebaseConfig = {
    apiKey: runtimeConfig.public.firebaseApiKey,
    authDomain: runtimeConfig.public.firebaseAuthDomain,
    projectId: runtimeConfig.public.firebaseProjectId,
    storageBucket: runtimeConfig.public.firebaseStorageBucket,
    messagingSenderId: runtimeConfig.public.firebaseMessagingSenderId,
    appId: runtimeConfig.public.firebaseAppId,
    measurementId: runtimeConfig.public.firebaseMeasurementId,
  }

  // 🔥 STEP 3: Domain-based configs
  const firebaseProdConfig = {
    apiKey: "AIzaSyBlazMx7qCUyo1Tle7o5b7zn-GWXYSZ3io",
    authDomain: "dartcloudfunctions-prod.firebaseapp.com",
    projectId: "dartcloudfunctions-prod",
    storageBucket: "dartcloudfunctions-prod.firebasestorage.app",
    messagingSenderId: "89272998512",
    appId: "1:89272998512:web:b35918adc07df388b072b5"
  }

  const firebaseDevConfig = FALLBACK_FIREBASE_CONFIG

  // 🔥 STEP 4: Final config priority
  let firebaseConfig

  if (isProdDomain) {
    firebaseConfig = firebaseProdConfig
  } else if (hasFirebaseConfig(runtimeFirebaseConfig)) {
    firebaseConfig = runtimeFirebaseConfig
  } else {
    firebaseConfig = firebaseDevConfig
  }

  // 🔥 STEP 5: Initialize safely (NO DUPLICATES)
  const app = getApps().length ? getApps()[0] : initializeApp(firebaseConfig)
  const auth = getAuth(app)

  // Providers
  const googleProvider = new GoogleAuthProvider()
  googleProvider.addScope('email')
  googleProvider.addScope('profile')
  googleProvider.setCustomParameters({
    prompt: 'select_account',
  })

  const githubProvider = new GithubAuthProvider()
  const microsoftProvider = new OAuthProvider('microsoft.com')

  return {
    provide: {
      firebaseApp: app,
      firebaseAuth: auth,
      googleProvider,
      githubProvider,
      microsoftProvider
    }
  }
})