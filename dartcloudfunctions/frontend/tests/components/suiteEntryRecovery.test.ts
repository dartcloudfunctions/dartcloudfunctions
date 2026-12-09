import { flushPromises, mount } from '@vue/test-utils'
import { onMounted, ref } from 'vue'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import Entry from '../../pages/suite.vue'

const organization='11111111-1111-4111-8111-111111111111'
let suite:any,route:any,navigate:any
const wrappers:any[]=[]
async function page(){const w=mount(Entry);wrappers.push(w);await flushPromises();return w}
beforeEach(()=>{
 route={query:{organization}};navigate=vi.fn()
 suite={configured:true,begin:vi.fn(),load:vi.fn(),signIn:vi.fn()}
 Object.entries({ref,onMounted,useNuxtApp:()=>({$suiteFunctions:suite}),useRoute:()=>route,navigateTo:navigate,useHead:vi.fn(),definePageMeta:vi.fn()}).forEach(([name,value])=>vi.stubGlobal(name,value))
})
afterEach(()=>{wrappers.splice(0).forEach(w=>w.unmount());vi.unstubAllGlobals()})
describe('Suite entry safe read recovery',()=>{
 it.each([{status:503},{status:429,data:{error:'SUITE_ACCESS_BUSY'}},new TypeError('Failed to fetch')])('retries a transient session read without Google consent %j',async failure=>{
  suite.load.mockRejectedValueOnce(failure).mockResolvedValueOnce({})
  const w=await page();expect(w.text()).toContain('Retry opening workspace')
  expect(w.text()).not.toContain('Continue with your Aortem Google account')
  await w.get('button').trigger('click');await flushPromises()
  expect(suite.load).toHaveBeenCalledTimes(2);expect(suite.signIn).not.toHaveBeenCalled()
  expect(navigate).toHaveBeenCalledWith({path:'/StandardPage',query:{organization}})
 })
 it.each([{status:401},{status:403},{status:429,data:{error:'FREE_USAGE_LIMIT_REACHED'}}])('retains normal sign-in/access handling for a non-transient failure %j',async failure=>{
  suite.load.mockRejectedValueOnce(failure);const w=await page()
  expect(w.text()).not.toContain('Retry opening workspace')
  expect(w.text()).toContain('Continue with your Aortem Google account')
  expect(navigate).not.toHaveBeenCalled()
 })
 it('does not repeat Google if the post-login session load fails',async()=>{
  suite.load.mockRejectedValueOnce({data:{error:'SUITE_SIGN_IN_REQUIRED'}}).mockResolvedValueOnce({})
  suite.signIn.mockRejectedValueOnce({status:503})
  const w=await page();await w.get('button').trigger('click');await flushPromises()
  expect(w.text()).toContain('Retry opening workspace')
  await w.get('button').trigger('click');await flushPromises()
  expect(suite.signIn).toHaveBeenCalledTimes(1);expect(suite.load).toHaveBeenCalledTimes(2)
 })
 it('rejects an invalid organization before authentication or navigation',async()=>{
  route.query.organization='invalid';const w=await page()
  expect(w.find('button').exists()).toBe(false);expect(suite.begin).not.toHaveBeenCalled();expect(suite.load).not.toHaveBeenCalled();expect(suite.signIn).not.toHaveBeenCalled();expect(navigate).not.toHaveBeenCalled()
 })
})
