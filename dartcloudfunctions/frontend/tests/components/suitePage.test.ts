import { flushPromises, mount } from '@vue/test-utils'
import { computed, onMounted, reactive, ref, watch, nextTick } from 'vue'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import SuitePage from '../../components/suite/FunctionWorkspace.vue'

const org = '11111111-1111-4111-8111-111111111111'
let suite: any, route: any
const wrappers: any[] = []
const button = (wrapper: any, label: string) => wrapper.findAll('button').find((b: any) => b.text() === label)!
async function page(role = 'owner') {
  suite.load.mockImplementation(async () => { suite.context.value = { role }; return suite.context.value })
  const wrapper = mount(SuitePage); wrappers.push(wrapper); await flushPromises(); return wrapper
}
beforeEach(() => {
  route = { query: { organization: org } }
  suite = { configured: true, context: ref(null), begin: vi.fn(), load: vi.fn(), signIn: vi.fn(), logout: vi.fn(),
    request: vi.fn(async (path: string, method = 'GET') => method === 'GET' && path === '/functions'
      ? { functions: [], nextCursor: null } : { id: 'saved-function' }) }
  Object.entries({ computed, onMounted, reactive, ref, watch, useRoute: () => route,
    useNuxtApp: () => ({ $suiteFunctions: suite }), useHead: vi.fn(), definePageMeta: vi.fn() })
    .forEach(([name, value]) => vi.stubGlobal(name, value))
})
afterEach(() => { wrappers.splice(0).forEach(w => w.unmount()); vi.unstubAllGlobals(); vi.restoreAllMocks() })

describe('suite function customer workflow', () => {
  it('rechecks unsaved edits before retrying a failed draft selection', async () => {
    suite.request.mockResolvedValueOnce({functions:[{id:'another-function',name:'Another draft',status:'draft'}],nextCursor:null})
    const wrapper=await page()
    suite.request.mockRejectedValueOnce({status:503})
    await wrapper.findAll('button').find((b:any)=>b.text().includes('Another draft'))!.trigger('click'); await flushPromises()
    await wrapper.get('#function-name').setValue('New unsaved edits')
    const confirm=vi.spyOn(window,'confirm').mockReturnValue(false)
    const count=suite.request.mock.calls.length
    await button(wrapper,'Retry loading').trigger('click'); await flushPromises()
    expect(confirm).toHaveBeenCalled()
    expect(wrapper.get('#function-name').element.value).toBe('New unsaved edits')
    expect(suite.request).toHaveBeenCalledTimes(count)
  })
  it('keeps a failed initial read distinct from an empty workspace and retries GET without Google', async () => {
    suite.request.mockRejectedValueOnce({status:503})
    const wrapper = await page()
    expect(wrapper.text()).toContain('could not be loaded')
    expect(wrapper.text()).not.toContain('will appear here')
    expect(wrapper.find('form').exists()).toBe(false)
    expect(button(wrapper, 'New draft')).toBeUndefined()
    await button(wrapper, 'Retry loading').trigger('click'); await flushPromises()
    expect(wrapper.find('form').exists()).toBe(true)
    expect(suite.request.mock.calls.map((c:any[]) => c[0])).toEqual(['/functions','/functions'])
    expect(suite.load).toHaveBeenCalledTimes(1)
    expect(suite.signIn).not.toHaveBeenCalled()
  })
  it('preserves unsaved text through a busy read and recovery', async () => {
    const wrapper=await page()
    await wrapper.get('#function-name').setValue('Unsaved work')
    suite.request.mockRejectedValueOnce({status:429,data:{error:'SUITE_ACCESS_BUSY'}})
    await button(wrapper,'Refresh list').trigger('click'); await flushPromises()
    expect(wrapper.get('[role="alert"]').text()).toContain('busy')
    await button(wrapper,'Retry loading').trigger('click'); await flushPromises()
    expect(wrapper.get('#function-name').element.value).toBe('Unsaved work')
    expect(suite.request.mock.calls.every((c:any[]) => !c[1] || c[1]==='GET')).toBe(true)
  })
  it('does not replay a save when its following list refresh fails', async () => {
    const wrapper=await page()
    await wrapper.get('#function-name').setValue('Saved once')
    suite.request.mockResolvedValueOnce({id:'saved-function'}).mockRejectedValueOnce({status:503})
    await wrapper.get('form').trigger('submit'); await flushPromises()
    expect(wrapper.text()).toContain('Draft saved.')
    await button(wrapper,'Retry loading').trigger('click'); await flushPromises()
    expect(suite.request.mock.calls.filter((c:any[]) => c[1]==='POST')).toHaveLength(1)
    expect(suite.request.mock.calls.filter((c:any[]) => c[1]==='PUT')).toHaveLength(0)
  })
  it('does not replay a deletion when its following list refresh fails', async () => {
    const wrapper=await page()
    await wrapper.get('#function-name').setValue('Delete once')
    await wrapper.get('form').trigger('submit'); await flushPromises()
    await button(wrapper,'Delete draft').trigger('click')
    suite.request.mockResolvedValueOnce({}).mockRejectedValueOnce({status:503})
    await button(wrapper,'Confirm deletion').trigger('click'); await flushPromises()
    expect(wrapper.text()).toContain('Draft deleted.')
    await button(wrapper,'Retry loading').trigger('click'); await flushPromises()
    expect(suite.request.mock.calls.filter((c:any[]) => c[1]==='DELETE')).toHaveLength(1)
  })
  it.each([{status:401},{status:403},{status:429,data:{error:'FREE_USAGE_LIMIT_REACHED'}}])('offers no read retry for an authentication, access or allowance failure %j', async failure => {
    suite.request.mockRejectedValueOnce(failure)
    const wrapper=await page()
    expect(button(wrapper,'Retry loading')).toBeUndefined()
    expect(wrapper.find('form').exists()).toBe(false)
  })
  it('does not offer automatic write retry after a rejected save', async () => {
    const wrapper=await page()
    await wrapper.get('#function-name').setValue('Keep once')
    suite.request.mockRejectedValueOnce({status:503})
    await wrapper.get('form').trigger('submit'); await flushPromises()
    expect(button(wrapper,'Retry loading')).toBeUndefined()
    expect(suite.request.mock.calls.filter((c:any[]) => c[1]==='POST')).toHaveLength(1)
  })
  it('creates and updates the saved draft through the suite API', async () => {
    const wrapper = await page()
    await wrapper.get('#function-name').setValue('Hello suite')
    await wrapper.get('#code_file').setValue('void main() {}')
    await wrapper.get('form').trigger('submit'); await flushPromises()
    expect(suite.request).toHaveBeenCalledWith('/functions', 'POST', expect.objectContaining({ name: 'Hello suite', code_file: 'void main() {}' }))
    expect(wrapper.text()).toContain('Draft saved.')
    await wrapper.get('#function-description').setValue('Updated')
    await wrapper.get('form').trigger('submit'); await flushPromises()
    expect(suite.request).toHaveBeenCalledWith('/functions/saved-function', 'PUT', expect.objectContaining({ description: 'Updated' }))
  })
  it('keeps entered work when shared capacity rejects a save', async () => {
    const wrapper = await page()
    await wrapper.get('#function-name').setValue('Keep my work')
    suite.request.mockRejectedValueOnce({ status: 503, data: { error: 'FREE_USAGE_LIMIT_REACHED' } })
    await wrapper.get('form').trigger('submit'); await flushPromises()
    expect(wrapper.get('#function-name').element.value).toBe('Keep my work')
    expect(wrapper.get('[role="alert"]').text()).toContain('no charge')
    expect(wrapper.find('[role="status"]').exists()).toBe(false)
  })
  it('requires confirmation before deleting a saved draft', async () => {
    const wrapper = await page()
    await wrapper.get('#function-name').setValue('Delete test')
    await wrapper.get('form').trigger('submit'); await flushPromises()
    await button(wrapper, 'Delete draft').trigger('click')
    expect(suite.request.mock.calls.some((c: any[]) => c[1] === 'DELETE')).toBe(false)
    await button(wrapper, 'Confirm deletion').trigger('click'); await flushPromises()
    expect(suite.request).toHaveBeenCalledWith('/functions/saved-function', 'DELETE')
    expect(wrapper.text()).toContain('Draft deleted.')
  })
  it('removes account data when canonical authentication is revoked', async () => {
    const wrapper = await page()
    await wrapper.get('#function-name').setValue('Private draft')
    suite.context.value = null; await nextTick()
    expect(wrapper.find('form').exists()).toBe(false)
    suite.context.value = { role: 'owner' }; await nextTick()
    expect(wrapper.find('form').exists()).toBe(false)
    await button(wrapper, 'Refresh list').trigger('click'); await flushPromises()
    expect(wrapper.get('#function-name').element.value).toBe('')
  })
  it('keeps viewers read only', async () => {
    const wrapper = await page('viewer')
    expect(wrapper.get('fieldset').attributes('disabled')).toBeDefined()
    expect(button(wrapper, 'Save draft')).toBeUndefined()
    expect(wrapper.text()).toContain('You have view access')
    await wrapper.get('form').trigger('submit'); await flushPromises()
    expect(suite.request.mock.calls.some((c: any[]) => c[1] === 'POST')).toBe(false)
  })
  it('rejects invalid organization entry before any request', async () => {
    route.query.organization = 'foreign'
    const wrapper = await page()
    expect(wrapper.text()).toContain('Open DartCloudFunctions from your organization')
    expect(suite.begin).not.toHaveBeenCalled(); expect(suite.request).not.toHaveBeenCalled()
  })
})
