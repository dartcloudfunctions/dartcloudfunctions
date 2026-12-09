<script setup>
import { ref } from 'vue'
import { useRouter } from 'vue-router'
import { signInWithGoogle, signInWithGithub, signInWithMicrosoft } from '~/services/auth.js'
import GithubIcon from '~/assets/icons/github.svg'
import GoogleIcon from '~/assets/icons/google.svg'
import MicrosoftIcon from '~/assets/icons/microsoft.svg'

const emit = defineEmits(['success', 'error'])
const loading = ref(false)
const errorMsg = ref('')
//
async function handleSocial(methodName, methodFunc) {
    loading.value = true;
    errorMsg.value = '';
    
    try {
        await methodFunc();
        emit('success', methodName);
    } catch (err) {
        console.error(err);
        errorMsg.value = `Login failed: ${err.message}`;
        emit('error', err);
    } finally {
        loading.value = false;
    }
}
</script>

<template>
    <div class="flex flex-col gap-3 w-full mt-6">

        <div class="w-[90%] mx-auto border-b border-[#B7B8B9] my-6"></div>
        
        <button @click="handleSocial('google', signInWithGoogle)" :disabled="loading"
            class="w-full border border-[#c9c9ca] shadow-md py-3 rounded-lg flex items-center justify-center gap-2 disabled:opacity-50 hover:bg-gray-50">
            <img :src="GoogleIcon" width="29" /><span>Google</span>
        </button>

        <button @click="handleSocial('github', signInWithGithub)" :disabled="loading"
            class="w-full border border-[#c9c9ca] shadow-md py-3 rounded-lg flex items-center justify-center gap-2 disabled:opacity-50 hover:bg-gray-50">
            <img :src="GithubIcon" width="28" /><span>GitHub</span>
        </button>

        <button @click="handleSocial('microsoft', signInWithMicrosoft)" :disabled="loading"
            class="w-full border border-[#c9c9ca] shadow-md py-3 rounded-lg flex items-center justify-center gap-2 disabled:opacity-50 hover:bg-gray-50">
            <img :src="MicrosoftIcon" width="28" /><span>Microsoft</span>
        </button>

        <p v-if="errorMsg" class="text-red-600 text-sm pt-2 text-center">{{ errorMsg }}</p>
    </div>
</template>