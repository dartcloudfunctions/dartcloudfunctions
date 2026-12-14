import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'
import { deleteApp } from 'firebase/app'
import { deleteUser, signInAnonymously, signOut } from 'firebase/auth'
import { deleteObject, getBytes, ref, uploadString } from 'firebase/storage'
import { firebaseTarget, demoProject } from '../utils/firebaseTarget.mjs'
import { firebaseServices } from '../utils/firebaseServices.mjs'

const target = firebaseTarget('http://127.0.0.1:5000', {})
assert.equal(target.config.projectId, demoProject)
const { auth, storage, app } = firebaseServices(target)
storage.maxOperationRetryTime = 3000
storage.maxUploadRetryTime = 3000
try {
  const { user } = await signInAnonymously(auth)
  const file = ref(storage, 'users/' + user.uid + '/' + randomUUID())
  await uploadString(file, 'DCF local test')
  assert.equal(new TextDecoder().decode(await getBytes(file)), 'DCF local test')
  await assert.rejects(getBytes(ref(storage, 'users/other/test')), { code: 'storage/unauthorized' })
  await deleteObject(file)
  await deleteUser(user)
  await signOut(auth)
  await assert.rejects(uploadString(file, 'denied'), { code: 'storage/unauthorized' })
  console.log('Local Auth, Storage round trip, owner isolation, cleanup and signed-out denial passed.')
} finally {
  await deleteApp(app)
}
