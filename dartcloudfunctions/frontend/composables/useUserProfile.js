import { ref } from 'vue';

// State defined OUTSIDE the function = Global Singleton
const globalAvatarUrl = ref(null);

export function useUserProfile() {
  const setGlobalAvatar = (url) => {
    if (
      globalAvatarUrl.value &&
      globalAvatarUrl.value.startsWith('blob:') &&
      globalAvatarUrl.value !== url
    ) {
      globalThis.URL.revokeObjectURL(globalAvatarUrl.value);
    }
    globalAvatarUrl.value = url;
  };

  return {
    globalAvatarUrl,
    setGlobalAvatar
  };
}
