// utils/toast.js
import { toast } from 'vue3-toastify'
import 'vue3-toastify/dist/index.css'

export const showToast = {
  success(message, options = {}) {
    toast.success(message, {
      position: 'top-right',
      autoClose: 3000,
      theme: 'colored',
      ...options,
    })
  },
  error(message, options = {}) {
    toast.error(message, {
      position: 'top-right',
      autoClose: 3000,
      theme: 'colored',
      ...options,
    })
  },
  info(message, options = {}) {
    toast.info(message, {
      position: 'top-right',
      autoClose: 3000,
      theme: 'colored',
      ...options,
    })
  },
  warning(message, options = {}) {
    toast.warning(message, {
      position: 'top-right',
      autoClose: 3000,
      theme: 'colored',
      ...options,
    })
  },
}
