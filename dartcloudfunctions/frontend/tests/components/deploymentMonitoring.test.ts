import { describe, expect, test } from 'vitest'
import {
  createDeploymentProgressKey,
  deploymentMonitoringDefaults,
  getDeploymentFailureMessage,
  getDeploymentMonitoringMessage,
  getDeploymentPollingDelayMs,
  hasDeploymentMonitoringTimedOut,
  isDeploymentTerminalEventType,
  isDeploymentTerminalStatus,
} from '~/utils/deploymentMonitoring'

describe('deployment monitoring', () => {
  test('detects terminal deployment states and event types', () => {
    expect(isDeploymentTerminalStatus('succeeded')).toBe(true)
    expect(isDeploymentTerminalStatus('failed')).toBe(true)
    expect(isDeploymentTerminalStatus('deploying')).toBe(false)
    expect(isDeploymentTerminalEventType('deployment.succeeded')).toBe(true)
    expect(isDeploymentTerminalEventType('deployment.failed')).toBe(true)
    expect(isDeploymentTerminalEventType('deployment.deploying')).toBe(false)
  })

  test('backs off polling as monitoring runs longer', () => {
    expect(getDeploymentPollingDelayMs({ elapsedMs: 10_000 })).toBe(3000)
    expect(getDeploymentPollingDelayMs({ elapsedMs: 45_000 })).toBe(5000)
    expect(
      getDeploymentPollingDelayMs({
        elapsedMs: deploymentMonitoringDefaults.slowAfterMs + 1,
      }),
    ).toBe(10000)
    expect(
      getDeploymentPollingDelayMs({
        elapsedMs: deploymentMonitoringDefaults.stalledAfterMs + 1,
      }),
    ).toBe(20000)
    expect(getDeploymentPollingDelayMs({ elapsedMs: 11 * 60 * 1000 })).toBe(
      30000,
    )
  })

  test('returns long-running and timeout user messages', () => {
    expect(
      getDeploymentMonitoringMessage({
        elapsedMs: deploymentMonitoringDefaults.slowAfterMs + 1,
      }),
    ).toContain('taking longer than expected')
    expect(
      getDeploymentMonitoringMessage({
        timedOut: true,
      }),
    ).toContain('timed out')
    expect(
      hasDeploymentMonitoringTimedOut({
        elapsedMs: deploymentMonitoringDefaults.timeoutMs,
      }),
    ).toBe(true)
  })

  test('builds a progress key from status and latest event', () => {
    const key = createDeploymentProgressKey({
      status: 'deploying',
      events: [
        {
          id: 'old',
          eventType: 'deployment.started',
          createdAt: '2026-06-09T18:00:00.000Z',
          message: 'Started',
        },
        {
          id: 'new',
          eventType: 'deployment.deploying',
          createdAt: '2026-06-09T18:01:00.000Z',
          message: 'Submitting provider deployment',
        },
      ],
    })

    expect(key).toContain('deploying|new|deployment.deploying')
    expect(key).toContain('Submitting provider deployment')
  })

  test('surfaces failed deployment details from the events API', () => {
    const message = getDeploymentFailureMessage({
      deployment: {
        status: 'failed',
        errorMessage: 'Deployment command failed',
      },
      events: [
        {
          id: 'failed',
          eventType: 'deployment.failed',
          level: 'error',
          createdAt: '2026-06-11T12:00:00.000Z',
          message: 'Deployment command failed.',
          details: {
            stderrTail:
              'pubspec.yaml: Error on line 4, column 8: Version constraint must be valid.',
            stdoutTail: 'Running dart pub get',
          },
        },
      ],
    })

    expect(message).toContain('Deployment command failed.')
    expect(message).toContain('Version constraint must be valid')
  })

  test('falls back to deployment error message when events are generic', () => {
    const message = getDeploymentFailureMessage({
      deployment: {
        status: 'failed',
        errorMessage: 'Dockerfile must start with FROM.',
      },
      events: [
        {
          id: 'failed',
          eventType: 'deployment.failed',
          level: 'error',
          createdAt: '2026-06-11T12:00:00.000Z',
          message: '',
          details: {},
        },
      ],
    })

    expect(message).toBe('Dockerfile must start with FROM.')
  })
})
