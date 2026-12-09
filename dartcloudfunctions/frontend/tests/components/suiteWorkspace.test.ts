import { describe, expect, it } from 'vitest'
import { isRecoverableSuiteRead, isSuiteApiRequest, parseSuiteWorkspace, suiteFailureMessage } from '../../utils/suiteWorkspace'
const org = '11111111-1111-4111-8111-111111111111'
const app = '22222222-2222-4222-8222-222222222222'
const fixture = () => ({ organizationId:org,productTenantId:`suite-${org}`,productKey:'dartcloudfunctions',
  role:'owner',planCode:'aortem_standard',contractRevision:1,
  workspace:{applicationId:app,projectId:`suite-${app}`,environments:['development','production']} })
describe('suite workspace boundary', () => {
  it('separates a busy read from an exhausted allowance and a sign-in failure',()=>{
    expect(isRecoverableSuiteRead({status:429,data:{error:'SUITE_ACCESS_BUSY'}})).toBe(true)
    expect(suiteFailureMessage({status:429,data:{error:'SUITE_ACCESS_BUSY'}})).toContain('busy')
    expect(isRecoverableSuiteRead(new TypeError('Failed to fetch'))).toBe(true)
    expect(isRecoverableSuiteRead({status:503})).toBe(true)
    expect(isRecoverableSuiteRead({status:429,data:{error:'FREE_USAGE_LIMIT_REACHED'}})).toBe(false)
    expect(isRecoverableSuiteRead({status:401})).toBe(false)
    expect(isRecoverableSuiteRead({status:403})).toBe(false)
    expect(isRecoverableSuiteRead({status:429})).toBe(false)
    expect(isRecoverableSuiteRead({data:{error:'SUITE_SIGN_IN_REQUIRED'}})).toBe(false)
  })
  it('accepts the current canonical workspace',()=>expect(parseSuiteWorkspace(fixture(),org).workspace.applicationId).toBe(app))
  it.each(['organizationId','productTenantId','productKey','planCode','role','contractRevision'] as const)('rejects mismatched %s',key=>{
    const value:any=fixture();value[key]='untrusted';expect(()=>parseSuiteWorkspace(value,org)).toThrow()
  })
  it('rejects a foreign application project and incomplete environments',()=>{
    const value=fixture();value.workspace.projectId='foreign';expect(()=>parseSuiteWorkspace(value,org)).toThrow()
    const next=fixture();next.workspace.environments=['production'];expect(()=>parseSuiteWorkspace(next,org)).toThrow()
  })
  it('isolates suite expiration handling to the configured API origin',()=>{
    expect(isSuiteApiRequest('https://api.example.com/api/suite/session','https://api.example.com')).toBe(true)
    expect(isSuiteApiRequest('https://foreign.example/api/suite/session','https://api.example.com')).toBe(false)
    expect(isSuiteApiRequest('https://api.example.com/api/v1/auth/login','https://api.example.com')).toBe(false)
  })
  it('explains allowance failures without suggesting payment or retry loops',()=>{
    expect(suiteFailureMessage({data:{error:'FREE_USAGE_LIMIT_REACHED'}})).toContain('no charge')
    expect(suiteFailureMessage({status:401})).toContain('Aortem Google account')
  })
})
