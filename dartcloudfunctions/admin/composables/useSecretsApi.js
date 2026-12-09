import { ref } from 'vue';
import { useApiV1BaseUrl } from './useApiBaseUrl';

export function useSecretApi() {
  const secretKey = ref(null);
  const error = ref(null);
  const isLoading = ref(false);

  const fetchSecret = async () => {
    isLoading.value = true;
    
    // Fix 1: Read token inside the function so it's always fresh
    const idToken = globalThis.localStorage.getItem('idToken'); 

    try {
      const response = await globalThis.fetch(`${useApiV1BaseUrl()}/enterprise/form-key`, {
        headers: {
          Authorization: `Bearer ${idToken}`,
        },
      });
      
      if (!response.ok) {
        throw new Error(`Error fetching secret: ${response.statusText}`);
      }
      
      const responseBody = await response.json();
      
      // Fix 2: Navigate the correct JSON path from your screenshot
      if (responseBody.data && responseBody.data.enterprise_form_key) {
        secretKey.value = responseBody.data.enterprise_form_key;
      } else {
        throw new Error("API key missing in response");
      }
      
    } catch (err) {
      console.error(err);
      error.value = err;
    } finally {
      isLoading.value = false;
    }
  };

  return {
    secretKey,
    error,
    isLoading,
    fetchSecret,
  };
}
