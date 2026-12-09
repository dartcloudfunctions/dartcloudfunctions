<template>
  <NuxtPage />

  <ClientOnly>
    <div
      v-if="isSessionExpiredVisible"
      class="session-expired-backdrop"
      role="presentation"
    >
      <section
        aria-labelledby="session-expired-title"
        aria-modal="true"
        class="session-expired-dialog"
        role="dialog"
      >
        <h2 id="session-expired-title">Session Expired</h2>
        <p>Your session has expired. Please sign in again to continue.</p>
        <button type="button" @click="confirmSessionExpired">OK</button>
      </section>
    </div>
  </ClientOnly>
</template>

<script setup lang="ts">
const {
  isSessionExpiredVisible,
  confirmSessionExpired,
} = useSessionExpiration()
</script>

<style scoped>
.session-expired-backdrop {
  align-items: center;
  background: rgb(15 23 42 / 64%);
  display: flex;
  inset: 0;
  justify-content: center;
  padding: 24px;
  position: fixed;
  z-index: 10000;
}

.session-expired-dialog {
  background: #fff;
  border: 1px solid #d8dee9;
  border-radius: 8px;
  box-shadow: 0 18px 48px rgb(15 23 42 / 24%);
  max-width: 420px;
  padding: 24px;
  text-align: left;
  width: min(100%, 420px);
}

.session-expired-dialog h2 {
  color: #111827;
  font-size: 20px;
  font-weight: 700;
  line-height: 1.25;
  margin: 0 0 12px;
}

.session-expired-dialog p {
  color: #374151;
  font-size: 15px;
  line-height: 1.5;
  margin: 0 0 20px;
}

.session-expired-dialog button {
  background: #2563eb;
  border: 0;
  border-radius: 6px;
  color: #fff;
  cursor: pointer;
  display: inline-flex;
  font-size: 14px;
  font-weight: 700;
  justify-content: center;
  line-height: 1;
  min-width: 76px;
  padding: 11px 18px;
}

.session-expired-dialog button:focus-visible {
  outline: 3px solid rgb(37 99 235 / 28%);
  outline-offset: 2px;
}
</style>
