<template>
  <div class="p-4 md:p-8 space-y-8">
    <!-- 🔑 Password Settings -->
    <section>
      <h2 class="text-xl font-semibold flex items-center gap-2">
        <LockIcon /> 
        Password Settings
      </h2>

      <div class="flex flex-col md:flex-row items-center justify-between gap-4 mt-2">
        <p class="text-gray-500 text-sm">
          Request to change your password by email
        </p>

        <button class="hover:bg-gray-50 border border-gray-300 rounded px-4 py-2">
          Change Password
        </button>
      </div>
    </section>

    <hr />

    <!-- 🔒 2-Step Verification -->
    <section>
      <div class="flex flex-col md:flex-row justify-between items-center pt-4 gap-4">
        <div>
          <h3 class="font-medium text-lg">2-Step Verification</h3>
          <p class="text-gray-500 text-sm">Extra security for your account</p>
        </div>
      </div>
    </section>

    <hr />

    <!-- 🚫 Deactivate Account -->
    <section>
      <div class="flex flex-col md:flex-row justify-between items-center gap-4 pb-2">
        <div>
          <h3 class="font-medium text-lg">Deactivate my account</h3>
          <p class="text-gray-500 text-sm">You can reactivate anytime.</p>
        </div>

        <button
          class="border text-yellow-700 border-yellow-700 hover:bg-yellow-100 rounded px-4 py-2"
        >
          Deactivate
        </button>
      </div>
    </section>

    <hr />

    <!-- ❌ Delete Account -->
    <section>
      <div class="flex flex-col md:flex-row justify-between items-center gap-4">
        <div>
          <h3 class="font-medium text-lg">Delete account</h3>
          <p class="text-gray-500 text-sm">
            Your account will be permanently deleted.
          </p>
        </div>

        <button
          class="rounded border border-red-400 hover:bg-red-50 text-red-500 px-4 py-2"
        >
          Delete
        </button>
      </div>
    </section>
  </div>
</template>

<script setup></script>
