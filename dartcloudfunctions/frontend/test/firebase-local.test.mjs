import { test } from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import vm from 'node:vm'
import { firebaseTarget, productionOrigin, productionProject, demoProject } from '../utils/firebaseTarget.mjs'

const live = {
  firebaseProjectId: productionProject, firebaseAppId: 'sample',
  firebaseAuthDomain: productionProject + '.firebaseapp.com',
  firebaseApiKey: 'placeholder', firebaseStorageBucket: productionProject + '.appspot.com',
}

test('loopback and dev server ignore live Firebase settings', () => {
  for (const origin of ['http://localhost:5000', 'https://127.0.0.1', 'http://[::1]:3000', 'http://0.0.0.0']) {
    const target = firebaseTarget(origin, { ...live, apiBaseUrl: 'http://127.0.0.1:8080' })
    assert.ok(target.local)
    assert.equal(target.config.projectId, demoProject)
    assert.equal(target.config.storageBucket, demoProject + '.appspot.com')
    assert.doesNotMatch(JSON.stringify(target), /dartcloudfunctions-prod|placeholder/)
  }
  assert.equal(firebaseTarget('https://dev.example.org', live, true).config.projectId, demoProject)
})

test('refuse remote API and deployment endpoints locally', () => {
  for (const key of ['apiBaseUrl', 'deploymentApiBaseUrl']) {
    assert.throws(() => firebaseTarget('http://localhost', { [key]: 'https://localhost.example.org' }))
  }
})

test('missing config and mismatched origins fail closed', () => {
  assert.throws(() => firebaseTarget(productionOrigin, {}))
  assert.throws(() => firebaseTarget('https://preview.example.org', live))
  assert.throws(() => firebaseTarget(productionOrigin + '.example.org', live))
  assert.throws(() => firebaseTarget('https://preview.example.org', { ...live, firebaseProjectId: 'preview' }))
  assert.throws(() => firebaseTarget(productionOrigin, { ...live, firebaseProjectId: 'preview' }))
  assert.equal(firebaseTarget(productionOrigin, live).config.projectId, productionProject)
  assert.equal(firebaseTarget('https://preview.example.org', { ...live, firebaseProjectId: 'preview',
    firebaseAuthDomain: 'preview.firebaseapp.com', firebaseStorageBucket: '' }).local, false)
})

test('local and preview workers never import scripts', () => {
  const code = readFileSync(new URL('../public/firebase-messaging-sw.js', import.meta.url), 'utf8')
  for (const origin of ['http://localhost', 'https://preview.example.org']) {
    const imports = []
    assert.throws(() => vm.runInNewContext(code, { self: { location: { origin } },
      importScripts: url => imports.push(url) }), /disabled/)
    assert.deepEqual(imports, [])
  }
  assert.doesNotMatch(code, /AIza|dartcloudfunctions-prod/)
})
