import { webConfig, productionProject } from '~/utils/firebaseTarget.mjs'

// Static Hosting serves this prerendered file to the classic messaging worker.
// Keep the export limited to public Web SDK fields.
export default defineEventHandler((event) => {
  const config = webConfig(useRuntimeConfig(event).public)
  setResponseHeader(event, 'Content-Type', 'application/javascript')
  const enabled = config.projectId === productionProject &&
    config.apiKey && config.appId && config.messagingSenderId
  return enabled ? 'firebase.initializeApp(' + JSON.stringify(config) + ')' : '// Push disabled for this build.'
})
