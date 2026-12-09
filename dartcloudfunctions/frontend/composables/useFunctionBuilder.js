import { reactive } from 'vue'

const state = reactive({
  code: '',
  docker: '',
  yaml: '',
  runtime: '',
  name: '',
  description: '',
  triggerType: 'public',
  createdFunction: null
})

export const useFunctionBuilder = () => state

export const resetFunctionBuilder = () => {
  state.code = ''
  state.docker = ''
  state.yaml = ''
  state.runtime = ''
  state.name = ''
  state.description = ''
  state.triggerType = 'public'
  state.createdFunction = null
}
