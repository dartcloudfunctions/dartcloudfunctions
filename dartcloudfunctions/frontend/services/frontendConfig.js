export async function loadFrontendConfig() {
  const response = await globalThis.fetch('/api/frontend-config');
  if (!response.ok) throw new Error('Failed to fetch frontend config');
  const data = await response.json();

  return {
    firebaseProjectId: data.firebaseProjectId,
    firebaseWebApiKey: data.firebaseWebApiKey,
    stripePublishableKey: data.stripePublishableKey,
  };
}
