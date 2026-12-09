<template>
  <div class="fixed inset-0 z-50 flex items-center justify-center bg-black/40">
    <div class="w-full max-w-xl rounded-xl shadow-lg bg-white">
      <!-- 🔹 Header -->
      <header class="flex items-center justify-between border-b p-6">
        <h2 class="text-lg font-semibold text-gray-900">Additional details</h2>

        <button
          @click="$emit('close')"
          class="text-gray-400 hover:text-gray-600 transition-colors"
        >
          <svg
            xmlns="http://www.w3.org/2000/svg"
            class="h-5 w-5"
            fill="none"
            viewBox="0 0 24 24"
            stroke="currentColor"
          >
            <path
              stroke-linecap="round"
              stroke-linejoin="round"
              stroke-width="2"
              d="M6 18L18 6M6 6l12 12"
            />
          </svg>
        </button>
      </header>

      <!-- 🔹 Info Banner -->
      <div class="flex items-start gap-2 bg-gray-100 px-6 py-4 text-sm text-gray-700">
        <span class="mt-1.5 text-indigo-500">
          <svg class="h-4 w-4" fill="currentColor" viewBox="0 0 20 20">
            <path
              fill-rule="evenodd"
              d="M18 10A8 8 0 11... your icon path ..."
            />
          </svg>
        </span>
        <p>
          We need some additional details before you proceed to the web app
        </p>
      </div>

      <!-- 🔹 Body -->
      <main class="space-y-4 px-6 py-6">
        <h3 class="text-lg font-medium text-gray-900">
          Tell us more about your company — let’s build the perfect enterprise
          solution together.
        </h3>

        <!-- 🧾 Form -->
        <form @submit.prevent="handleSubmit" class="space-y-4">
          <!-- Organization Name -->
          <div>
            <label class="block text-sm font-medium text-gray-700">
              Organisation name *
            </label>
            <input v-model="form.orgName" type="text" class="input" required />
          </div>

          <!-- Work Email -->
          <div>
            <label class="block text-sm font-medium text-gray-700">
              Work Email *
            </label>
            <input v-model="form.email" type="email" class="input" required />
          </div>

          <!-- Website -->
          <div>
            <label class="block text-sm font-medium text-gray-700">
              Organisation website *
            </label>
            <input v-model="form.website" type="url" class="input" required />
          </div>

          <!-- Size + Industry -->
          <div class="grid grid-cols-2 gap-4">
            <div>
              <label class="block text-sm font-medium text-gray-700">
                Organization Size *
              </label>
              <input v-model="form.size" type="text" class="input" required />
            </div>

            <div>
              <label class="block text-sm font-medium text-gray-700">
                Industry *
              </label>
              <input v-model="form.industry" type="text" class="input" required />
            </div>
          </div>

          <!-- Optional Message -->
          <div>
            <label class="block text-sm font-medium text-gray-700">
              More information (optional)
            </label>
            <textarea
              v-model="form.message"
              rows="3"
              class="input resize-none"
            ></textarea>
          </div>

          <!-- 🔹 Footer -->
          <footer class="flex justify-end gap-4 pt-4">
            <button
              type="button"
              @click="$emit('close')"
              class="rounded-md bg-gray-100 px-4 py-2 text-sm text-gray-700 hover:bg-gray-200 transition-colors"
            >
              Cancel
            </button>
            <button
              type="submit"
              class="rounded-md bg-indigo-600 px-5 py-2 text-sm font-medium text-white hover:bg-indigo-700 transition-colors"
            >
              Submit
            </button>
          </footer>
        </form>
      </main>
    </div>
  </div>
</template>

<script setup>
import { reactive } from 'vue'

/* =======================================================
   🧾 Reactive Form State
======================================================= */
const form = reactive({
  orgName: '',
  email: '',
  website: '',
  size: '',
  industry: '',
  message: ''
})

/* =======================================================
   🚀 Submit Handler
======================================================= */
function handleSubmit() {
  globalThis.console.log('Submitted form:', form)
  // Optionally emit or close modal here
}
//
</script>

<style scoped>
.input {
  width: 100%;
  border-radius: 0.375rem;
  border: 1px solid #d1d5db;
  background-color: #fff;
  padding: 0.5rem 0.75rem;
  font-size: 0.875rem;
  color: #111827;
  outline: none;
  transition: box-shadow 0.2s, border-color 0.2s;
}

.input:focus {
  border-color: #6366f1;
  box-shadow: 0 0 0 2px #6366f1;
}
</style>
