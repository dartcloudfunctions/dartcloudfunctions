import { getApps, initializeApp } from 'firebase/app'
import { connectAuthEmulator, getAuth } from 'firebase/auth'
import { connectStorageEmulator, getStorage } from 'firebase/storage'

const connections = new WeakMap()

export function firebaseServices({ config, local }) {
  const existing = getApps().find(app => app.name === '[DEFAULT]')
  if (existing && ['projectId', 'appId', 'apiKey', 'authDomain', 'storageBucket']
    .some(key => existing.options[key] !== config[key])) {
    throw new Error('Firebase configuration changed. Reload before continuing.')
  }
  const app = existing || initializeApp(config)
  if (connections.has(app)) return connections.get(app)
  const auth = getAuth(app)
  if (local) connectAuthEmulator(auth, 'http://127.0.0.1:9099')
  const storage = getStorage(app)
  if (local) connectStorageEmulator(storage, '127.0.0.1', 9199)
  const services = { app, auth, storage }
  connections.set(app, services)
  return services
}
