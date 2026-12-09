import { mount, flushPromises } from '@vue/test-utils'
import { onMounted, ref } from 'vue'
import { afterEach, beforeEach, expect, it, vi } from 'vitest'
import SuiteEntry from '../../pages/suite.vue'

const organization='11111111-1111-4111-8111-111111111111'
let suite:any, navigate:any, wrapper:any
beforeEach(() => {
  suite={configured:true,begin:vi.fn(),load:vi.fn().mockResolvedValue({}),signIn:vi.fn()}
  navigate=vi.fn()
  Object.entries({ref,onMounted,useRoute:()=>({query:{organization}}),useNuxtApp:()=>({$suiteFunctions:suite}),useHead:vi.fn(),definePageMeta:vi.fn(),navigateTo:navigate})
    .forEach(([name,value])=>vi.stubGlobal(name,value))
})
afterEach(()=>{wrapper?.unmount();vi.unstubAllGlobals()})
it('opens the established Standard product page after verifying the account',async()=>{
  wrapper=mount(SuiteEntry);await flushPromises()
  expect(suite.load).toHaveBeenCalledOnce()
  expect(navigate).toHaveBeenCalledWith({path:'/StandardPage',query:{organization}})
})
it('keeps a failed entry on sign-in without opening the native page',async()=>{
  suite.load.mockRejectedValue({status:401})
  wrapper=mount(SuiteEntry);await flushPromises()
  expect(navigate).not.toHaveBeenCalled()
  expect(wrapper.get('[role="alert"]').text()).toContain('sign-in expired')
})
