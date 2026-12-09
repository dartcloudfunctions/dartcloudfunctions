export const suiteUuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/
export type SuiteWorkspace = {
  organizationId: string
  productTenantId: string
  productKey: 'dartcloudfunctions'
  role: 'owner' | 'admin' | 'viewer'
  planCode: 'aortem_standard'
  contractRevision: number
  workspace: { applicationId: string; projectId: string; environments: string[] }
}

// Display validation only; the API rechecks membership and limits per operation.
export function parseSuiteWorkspace(value: any, organization: string): SuiteWorkspace {
  const workspace = value?.workspace
  if (!suiteUuid.test(organization) || value?.organizationId !== organization ||
      value?.productTenantId !== `suite-${organization}` || value?.productKey !== 'dartcloudfunctions' ||
      value?.planCode !== 'aortem_standard' || !['owner', 'admin', 'viewer'].includes(value?.role) ||
      !Number.isSafeInteger(value?.contractRevision) || value.contractRevision < 1 ||
      !workspace || !suiteUuid.test(workspace.applicationId) || workspace.projectId !== `suite-${workspace.applicationId}` ||
      !Array.isArray(workspace.environments) || workspace.environments.length !== 2 ||
      !workspace.environments.includes('development') || !workspace.environments.includes('production')) {
    throw new Error('Your workspace could not be verified. Open DartCloudFunctions from the Aortem console.')
  }
  return value
}

export function suiteFailureMessage(failure: any): string {
  const code = failure?.data?.error
  if (code === 'SUITE_ACCESS_BUSY') return 'Your workspace is busy. Your saved work and entered text are unchanged. Try again shortly.'
  if (code === 'SUITE_SIGN_IN_REQUIRED') return 'Continue with your Aortem Google account to open this workspace.'
  if (failure?.status === 401 || failure?.statusCode === 401 || code === 'SUITE_IDENTITY_REQUIRED')
    return 'Your sign-in expired. Continue with your Aortem Google account to sign in again.'
  if (code === 'SUITE_ACCESS_DENIED' || code === 'RESOURCE_ACCESS_DENIED')
    return 'This account cannot access this workspace. Check your organization in the Aortem console.'
  if (code === 'FUNCTION_NOT_EDITABLE')
    return 'This function can no longer be edited as a draft. Reload it to see its current state.'
  if (code === 'FREE_USAGE_LIMIT_REACHED' || /(?:LIMIT|CAPACITY|ALLOWANCE)/.test(code ?? ''))
    return 'This operation has reached a shared free-plan allowance. Your saved work is unchanged; no charge has been made.'
  return 'The operation could not be completed. Your entered text is still here. Try again or contact customer support.'
}

export function isRecoverableSuiteRead(failure: any): boolean {
  const code = failure?.data?.error
  const status = failure?.status ?? failure?.statusCode
  if (code === 'SUITE_SIGN_IN_REQUIRED' || code === 'SUITE_IDENTITY_REQUIRED' ||
      code === 'SUITE_ACCESS_DENIED' || code === 'RESOURCE_ACCESS_DENIED' ||
      /(?:LIMIT|CAPACITY|ALLOWANCE)/.test(code ?? '')) return false
  return code === 'SUITE_ACCESS_BUSY' || status >= 500 ||
    (!status && !code && /(?:fetch|network|timeout)/i.test(String(failure?.message ?? '')))
}

export function isSuiteApiRequest(input: RequestInfo | URL, base: string): boolean {
  try {
    const url = new URL(typeof input === 'string' ? input : input instanceof URL ? input.href : input.url)
    return url.origin === new URL(base).origin && url.pathname.startsWith('/api/suite/')
  } catch { return false }
}
