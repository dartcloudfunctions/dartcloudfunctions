import { defineNuxtPlugin, useRuntimeConfig } from 'nuxt/app'
import { GoogleAuthProvider, GithubAuthProvider, OAuthProvider } from 'firebase/auth'
import { firebaseTarget } from '../utils/firebaseTarget.mjs'
import { firebaseServices } from '../utils/firebaseServices.mjs'

export default defineNuxtPlugin({
  name: 'dcf-firebase',
  enforce: 'pre',
  setup() {
    const target = firebaseTarget(window.location.origin, useRuntimeConfig().public, import.meta.dev)
    const { app, auth, storage } = firebaseServices(target)
    const googleProvider = new GoogleAuthProvider()
    googleProvider.addScope('email')
    googleProvider.addScope('profile')
    googleProvider.setCustomParameters({ prompt: 'select_account' })

    return {
      provide: {
        firebaseApp: app,
        firebaseAuth: auth,
        firebaseStorage: storage,
        firebaseLocal: target.local,
        googleProvider,
        githubProvider: new GithubAuthProvider(),
        microsoftProvider: new OAuthProvider('microsoft.com'),
      },
    }
  },
})
