export const demoProject = 'demo-dartcloudfunctions'
export const productionProject = 'dartcloudfunctions-prod'
export const productionOrigin = 'https://app.dartcloudfunctions.com'

function loopback(url) {
  return ['http:', 'https:'].includes(url.protocol) &&
    ['localhost', '127.0.0.1', '[::1]', '0.0.0.0'].includes(url.hostname)
}

export function webConfig(cfg) {
  return {
    apiKey: cfg.firebaseApiKey,
    authDomain: cfg.firebaseAuthDomain,
    projectId: cfg.firebaseProjectId,
    storageBucket: cfg.firebaseStorageBucket,
    messagingSenderId: cfg.firebaseMessagingSenderId,
    appId: cfg.firebaseAppId,
    measurementId: cfg.firebaseMeasurementId,
  }
}

export function firebaseTarget(origin, cfg, dev = false) {
  const url = new URL(origin)
  if (dev || loopback(url)) {
    for (const api of [cfg.apiBaseUrl, cfg.deploymentApiBaseUrl].filter(Boolean)) {
      if (!loopback(new URL(api))) throw new Error('Local Firebase requires a local API URL.')
    }
    return {
      local: true,
      config: {
        apiKey: 'demo-only-key',
        projectId: demoProject,
        appId: '1:000000000000:web:0000000000000000000000',
        authDomain: 'localhost',
        storageBucket: demoProject + '.appspot.com',
      },
    }
  }

  const config = webConfig(cfg)
  if (url.protocol !== 'https:' || ![config.apiKey, config.authDomain, config.projectId,
    config.appId].every(v => typeof v === 'string' && v.trim())) {
    throw new Error('Hosted Firebase requires HTTPS and an explicit web app configuration.')
  }
  const prod = url.origin === productionOrigin
  if (prod !== (config.projectId === productionProject) ||
    (!prod && [config.authDomain, config.storageBucket].some(v => v?.startsWith(productionProject + '.')))) {
    throw new Error('Firebase project and hosting origin do not match.')
  }
  return { local: false, config }
}
