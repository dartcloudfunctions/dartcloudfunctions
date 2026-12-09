export const deploymentMonitoringDefaults = Object.freeze({
  initialDelayMs: 3000,
  maxDelayMs: 30000,
  slowAfterMs: 2 * 60 * 1000,
  stalledAfterMs: 5 * 60 * 1000,
  timeoutMs: 15 * 60 * 1000,
})

const terminalStatuses = new Set([
  'succeeded',
  'failed',
  'cancelled',
  'canceled',
  'undeployed',
  'undeploy_succeeded',
  'undeploy_failed',
])

const terminalEventTypes = new Set([
  'deployment.succeeded',
  'deployment.failed',
  'deployment.cancelled',
  'deployment.canceled',
  'deploy.succeeded',
  'deploy.failed',
  'undeploy.succeeded',
  'undeploy.failed',
])

export const normalizeDeploymentStatus = (status = '') =>
  status?.toString?.().trim().toLowerCase() || ''

export const isDeploymentTerminalStatus = (status = '') =>
  terminalStatuses.has(normalizeDeploymentStatus(status))

export const getDeploymentEventType = (event = {}) =>
  event?.eventType?.toString?.().trim() ||
  event?.event_type?.toString?.().trim() ||
  event?.type?.toString?.().trim() ||
  ''

export const isDeploymentTerminalEventType = (eventType = '') =>
  terminalEventTypes.has(eventType.toString().trim().toLowerCase())

const getEventTime = (event = {}) =>
  event?.createdAt || event?.created_at || event?.timestamp || event?.time || ''

const getEventTimeMs = (event = {}) => {
  const value = getEventTime(event)
  const timestamp = value ? new Date(value).getTime() : Number.NaN
  return Number.isFinite(timestamp) ? timestamp : 0
}

export const getLatestDeploymentEvent = (events = []) => {
  if (!Array.isArray(events) || !events.length) return null

  return [...events].sort((a, b) => getEventTimeMs(b) - getEventTimeMs(a))[0]
}

const stringifyDetailValue = (value, depth = 0) => {
  if (value == null || value === false) return ''

  if (typeof value === 'string') {
    return value.trim()
  }

  if (typeof value === 'number' || typeof value === 'boolean') {
    return value.toString()
  }

  if (Array.isArray(value)) {
    return value
      .map((entry) => stringifyDetailValue(entry, depth + 1))
      .filter(Boolean)
      .join('\n')
  }

  if (typeof value === 'object') {
    if (!Object.keys(value).length) return ''

    const preferredKeys = [
      'summary',
      'error',
      'message',
      'reason',
      'stderrTail',
      'stderr',
      'stdoutTail',
      'stdout',
      'expectedAction',
      'artifactError',
    ]

    const preferred = preferredKeys
      .map((key) => stringifyDetailValue(value[key], depth + 1))
      .filter(Boolean)

    if (preferred.length) {
      return preferred.join('\n')
    }

    if (depth < 2) {
      const nested = Object.values(value)
        .map((entry) => stringifyDetailValue(entry, depth + 1))
        .filter(Boolean)
      if (nested.length) {
        return nested.join('\n')
      }
    }

    try {
      return JSON.stringify(value)
    } catch {
      return ''
    }
  }

  return ''
}

const trimFailureMessage = (message = '', maxLength = 4000) => {
  const normalized = message
    .toString()
    .replace(/\r\n/g, '\n')
    .replace(/\n{3,}/g, '\n\n')
    .trim()

  if (normalized.length <= maxLength) return normalized

  return `...${normalized.slice(normalized.length - maxLength)}`
}

const isFailureEvent = (event = {}) => {
  const level = event?.level?.toString?.().trim().toLowerCase() || ''
  const eventType = getDeploymentEventType(event).toLowerCase()
  return level === 'error' || eventType.endsWith('.failed')
}

export const getDeploymentFailureMessage = ({
  deployment = {},
  events = [],
} = {}) => {
  const failedEvent = Array.isArray(events)
    ? [...events].sort((a, b) => getEventTimeMs(b) - getEventTimeMs(a)).find(isFailureEvent)
    : null
  const detailMessage = stringifyDetailValue(failedEvent?.details)
  const eventMessage = failedEvent?.message?.toString?.().trim?.() || ''
  const statusMessage =
    deployment?.errorMessage?.toString?.().trim?.() ||
    deployment?.error_message?.toString?.().trim?.() ||
    ''
  const parts = [eventMessage, detailMessage || statusMessage].filter(Boolean)

  return trimFailureMessage(parts.join('\n'))
}

export const createDeploymentProgressKey = ({ status = '', events = [] } = {}) => {
  const latestEvent = getLatestDeploymentEvent(events)
  return [
    normalizeDeploymentStatus(status),
    latestEvent?.id || '',
    getDeploymentEventType(latestEvent),
    getEventTime(latestEvent),
    latestEvent?.message || '',
  ].join('|')
}

export const getDeploymentPollingDelayMs = ({
  elapsedMs = 0,
  options = deploymentMonitoringDefaults,
} = {}) => {
  if (elapsedMs < 30 * 1000) return options.initialDelayMs
  if (elapsedMs < options.slowAfterMs) return 5000
  if (elapsedMs < options.stalledAfterMs) return 10000
  if (elapsedMs < 10 * 60 * 1000) return 20000
  return options.maxDelayMs
}

export const hasDeploymentMonitoringTimedOut = ({
  elapsedMs = 0,
  timeoutMs = deploymentMonitoringDefaults.timeoutMs,
} = {}) => elapsedMs >= timeoutMs

export const getDeploymentMonitoringMessage = ({
  elapsedMs = 0,
  idleMs = 0,
  timedOut = false,
  options = deploymentMonitoringDefaults,
} = {}) => {
  if (timedOut) {
    return 'Deployment monitoring timed out. Please retry or inspect deployment logs.'
  }

  if (
    elapsedMs >= options.slowAfterMs ||
    idleMs >= options.stalledAfterMs
  ) {
    return 'Deployment is taking longer than expected. Waiting for deployment status from the cloud provider...'
  }

  return ''
}
