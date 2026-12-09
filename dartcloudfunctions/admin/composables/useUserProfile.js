import { ref } from 'vue';

// State defined OUTSIDE the function = Global Singleton
const globalAvatarUrl = ref(null);

export function useUserProfile() {
  
  const setGlobalAvatar = (url) => {
    globalAvatarUrl.value = url;
  };

  return {
    globalAvatarUrl,
    setGlobalAvatar
  };
}