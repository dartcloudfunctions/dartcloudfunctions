import { getApps, initializeApp } from 'firebase/app'
import { getAuth, OAuthProvider, SAMLAuthProvider, setPersistence, browserLocalPersistence } from 'firebase/auth'

export default defineNuxtPlugin(async () => {
  const runtimeConfig = useRuntimeConfig()

  const firebaseConfig = {
    apiKey: runtimeConfig.public.firebaseApiKey,
    authDomain: runtimeConfig.public.firebaseAuthDomain,
    projectId: runtimeConfig.public.firebaseProjectId,
    storageBucket: runtimeConfig.public.firebaseStorageBucket,
    messagingSenderId: runtimeConfig.public.firebaseMessagingSenderId,
    appId: runtimeConfig.public.firebaseAppId,
    measurementId: runtimeConfig.public.firebaseMeasurementId,
  }

  const app = getApps().length > 0 ? getApps()[0]! : initializeApp(firebaseConfig)
  const auth = getAuth(app)
  await setPersistence(auth, browserLocalPersistence)

  const providerType = runtimeConfig.public.adminIdentityProviderType
  const providerId = runtimeConfig.public.adminIdentityProviderId
  const fullyQualifiedProviderId = `${providerType}.${providerId}`

  const adminIdentityProvider =
    providerType === 'saml'
      ? new SAMLAuthProvider(fullyQualifiedProviderId)
      : new OAuthProvider(fullyQualifiedProviderId)

  return {
    provide: {
      firebaseApp: app,
      firebaseAuth: auth,
      adminIdentityProvider,
    },
  }
})
