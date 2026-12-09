<script setup>
import { computed, ref, onMounted, watch } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useNuxtApp } from '#app';
import ForgotPswLayout from './ForgotPswLayout.vue';
import SocialLogins from './SocialLogins.vue';
import { getDeviceHeaders } from '~/utils/deviceInfo';
import { resolveInternalRedirectTarget, resolvePostLoginFallback } from '~/utils/internalRedirect';
import { getPreferredTenantId } from '~/utils/tenantAuthContext';

// Firebase Auth + Providers
const { $firebaseAuth: auth } = useNuxtApp();
import {
  signInWithEmailAndPassword,
  createUserWithEmailAndPassword,
  onAuthStateChanged,
  fetchSignInMethodsForEmail,
  linkWithCredential,
  sendEmailVerification,
  sendPasswordResetEmail,
  signOut,
} from 'firebase/auth';
import { showToast } from '~/utils/toast';
import { useMfa } from '~/composables/useMfa';
import {
  createPasswordLinkIntent,
  describeLinkIntent,
  formatSignInMethods,
  matchesLinkIntentEmail,
} from '~/utils/authLinking';
import { useAuthApiBaseUrl } from '~/composables/useApiBaseUrl';

// ✅ Add emits so parent (LoginPage) can track stage
const emit = defineEmits(['stage-change']);

const email = ref('');
const password = ref('');
const confirmPassword = ref('');
const mfaCode = ref('');
const mfaChallenge = ref({
  resolver: null,
  verificationId: '',
  hint: 'Enter the 6-digit code sent to your phone.',
  method: 'SMS verification',
  phoneNumber: '',
});
const isPasswordVisible = ref(false);
const isConfirmPasswordVisible = ref(false);
const loading = ref(false);

// Changed default from 'email' to 'login' to match the new UI structure 
// which shows Email + Password fields immediately.
const stage = ref('login'); 
const errorMsg = ref('');
const pendingLink = ref(null);
const route = useRoute();
const router = useRouter();
const mfa = useMfa(auth);

const normalizeEmail = e => e.trim().toLowerCase();
const API_BASE = useAuthApiBaseUrl();
const linkMsg = computed(() => describeLinkIntent(pendingLink.value));
const postAuthRedirect = computed(() =>
  resolveInternalRedirectTarget(route.query.redirect, resolvePostLoginFallback()),
);
const isInviteAcceptRedirect = target =>
  typeof target === 'string' && target.startsWith('/accept-invite');
const mfaRecaptchaId = 'mfa-login-recaptcha';
const maskedMfaPhoneNumber = computed(() => {
  const digits = (mfaChallenge.value.phoneNumber || '').replace(/\D/g, '')
  if (!digits) return ''
  if (digits.length <= 4) return digits
  return `${'*'.repeat(Math.max(0, digits.length - 4))}${digits.slice(-4)}`
})

// Watch stage changes and notify parent
watch(stage, val => emit('stage-change', val));
watch(email, val => {
  if (pendingLink.value && !matchesLinkIntentEmail(pendingLink.value, val)) {
    pendingLink.value = null;
  }
});

onMounted(() => {
  if (!auth) {
    console.error("Firebase auth not ready");
    return;
  }

  onAuthStateChanged(auth, () => {
    // your logic
  });
});

const togglePasswordVisibility = () => (isPasswordVisible.value = !isPasswordVisible.value);
const toggleConfirmPasswordVisibility = () => (isConfirmPasswordVisible.value = !isConfirmPasswordVisible.value);
function clearError() { errorMsg.value = ''; }
function clearPendingLink() { pendingLink.value = null; }
function resetMfaChallenge() {
  mfa.clearRecaptchaVerifier();
  mfaCode.value = '';
  mfaChallenge.value = {
    resolver: null,
    verificationId: '',
    hint: mfa.DEFAULT_HINT,
    method: mfa.DEFAULT_METHOD,
    phoneNumber: '',
  };
}

async function sendSignupVerificationEmail(user) {
  const loginUrl =
    typeof window !== 'undefined' ? new URL('/login', window.location.origin).toString() : undefined;

  await sendEmailVerification(
    user,
    loginUrl
      ? {
          url: loginUrl,
          handleCodeInApp: false,
        }
      : undefined,
  );
}

async function prepareSmsMfaChallenge(err) {
  const challenge = mfa.createSmsSignInChallenge(err)
  const verificationId = await mfa.sendSmsForSignIn(challenge, mfaRecaptchaId)

  mfaChallenge.value = {
    ...challenge,
    verificationId,
    hint: challenge.hintText || mfa.DEFAULT_HINT,
    method: challenge.method || mfa.DEFAULT_METHOD,
    phoneNumber: challenge.phoneNumber || '',
  }
  mfaCode.value = ''
  errorMsg.value = ''
  stage.value = 'mfa'
}

async function handleMfaRequired(err) {
  try {
    await prepareSmsMfaChallenge(err)
  } catch (challengeError) {
    errorMsg.value = challengeError.message || 'Two-factor verification is required.'
  }
}

// Helper to switch stages manually from the bottom links
function switchStage(newStage) {
  stage.value = newStage;
  clearError();
  password.value = '';
  confirmPassword.value = '';
  if (newStage !== 'mfa') {
    resetMfaChallenge();
  }
}

async function completePendingProviderLink(user, normalizedEmail) {
  const intent = pendingLink.value;
  if (!intent || intent.type !== 'provider-credential') {
    return null;
  }
  if (!matchesLinkIntentEmail(intent, normalizedEmail)) {
    return null;
  }

  try {
    await linkWithCredential(user, intent.pendingCredential);
  } catch (err) {
    if (err.code !== 'auth/provider-already-linked') {
      throw err;
    }
  }

  clearPendingLink();
  return intent.attemptedProviderLabel;
}

function handleLinkRequired(intent) {
  pendingLink.value = intent;
  email.value = intent.email;
  clearError();

  if (intent.type === 'provider-credential' && intent.existingMethods.includes('password')) {
    stage.value = 'login';
    password.value = '';
    confirmPassword.value = '';
  }
}

function handleLinkCompleted(payload) {
  clearPendingLink();

  if (payload?.linkedProviderLabel) {
    showToast.success(`${payload.linkedProviderLabel} linked successfully.`);
  }

  if (payload?.type === 'password-credential') {
    password.value = '';
    confirmPassword.value = '';
    stage.value = 'login';
  }
}

// Utility for backend POSTs
async function post(endpoint, data, token) {
  const response = await globalThis.fetch(`${API_BASE}${endpoint}`, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      // ✅ FIX 1: Send Token in Header
      ...(token ? { 'Authorization': `Bearer ${token}` } : {}),
      // ✅ Device tracking headers
      ...getDeviceHeaders(),
    },
    body: JSON.stringify(data)
  });

  let payload = null;
  try {
    payload = await response.json();
  } catch {
    payload = null;
  }

  if (!response.ok) {
    const error = new Error(
      payload?.details || payload?.error || `Request failed with status ${response.status}`,
    );
    error.code = payload?.code;
    error.status = response.status;
    error.payload = payload;
    throw error;
  }

  return payload;
}

function storeUserSession(user, idToken) {
  globalThis.localStorage?.setItem('idToken', idToken);
  globalThis.localStorage?.setItem('userEmail', user.email || '');
  globalThis.localStorage?.setItem('userName', user.displayName || '');
  globalThis.localStorage?.setItem('userUID', user.uid || '');
}

function storeBackendAuthContext(payload) {
  const data = payload?.data;
  if (!data || !globalThis.localStorage) {
    return;
  }

  const setJson = (key, value) => {
    globalThis.localStorage?.setItem(key, JSON.stringify(value ?? null));
  };
  const memberships = Array.isArray(data.tenants) ? data.tenants : [];
  const fallbackTenant = memberships[0] || {};
  const organizationName =
    data.active_tenant_name ||
    data.organization_name ||
    data.tenant_name ||
    fallbackTenant.organization_name ||
    fallbackTenant.tenant_name ||
    fallbackTenant.name ||
    '';

  globalThis.localStorage.setItem(
    'activeTenantId',
    data.active_tenant_id || data.user?.tenant_id || '',
  );
  globalThis.localStorage.setItem(
    'activeTenantRole',
    data.active_tenant_role || '',
  );
  globalThis.localStorage.setItem(
    'canonicalTenantId',
    data.canonical_tenant_id || data.user?.tenant_id || '',
  );
  globalThis.localStorage.setItem(
    'canonicalRole',
    data.canonical_role || data.user?.role || '',
  );
  globalThis.localStorage.setItem('current_organization', organizationName);
  globalThis.localStorage.setItem('organization_name', organizationName);
  setJson('tenantMemberships', memberships);
  setJson('backendAuthContext', data);
}

async function finalizeFirebaseSignIn(user, normalizedEmail) {
  const linkedProviderLabel = await completePendingProviderLink(user, normalizedEmail);
  const token = await user.getIdToken();

  const payload = await post(
    '/login',
    {
      email: normalizedEmail,
      password: password.value,
      idToken: token,
      tenant_id: getPreferredTenantId(),
    },
    token,
  );

  storeUserSession(user, token);
  storeBackendAuthContext(payload);

  return {
    linkedProviderLabel,
    loginData: payload?.data || payload || {},
  };
}

async function blockUntilVerified(user, fallbackMessage) {
  await user.reload().catch(() => {})

  if (user.email && !user.emailVerified) {
    const email = user.email
    try {
      await sendEmailVerification(user)
    } catch (_) {}

    await signOut(auth).catch(() => {})
    errorMsg.value = fallbackMessage || `Your email (${email}) is not verified yet. Please verify it before logging in.`
    return true
  }

  return false
}

// -----------------------------
// 🔹 EMAIL / PASSWORD FLOW
// -----------------------------
async function handleAuthSubmit() {
  clearError();
  loading.value = true;

  try {
    // Note: The 'email' stage logic is largely bypassed here since we default to 'login',
    // but kept for compatibility if stage gets set to 'email' programmatically.
    if (stage.value === 'email') {
      stage.value = 'login';
      return;
    }

    if (stage.value === 'mfa') {
      if (!mfaCode.value.trim()) {
        errorMsg.value = 'Verification code required';
        return;
      }

      const normalized = normalizeEmail(email.value || '');

      try {
        const userCredential = await mfa.resolveSmsSignIn(
          mfaChallenge.value,
          mfaChallenge.value.verificationId,
          mfaCode.value.trim(),
        )
        const { linkedProviderLabel } = await finalizeFirebaseSignIn(
          userCredential.user,
          normalized,
        )

        if (linkedProviderLabel) {
          showToast.success(`${linkedProviderLabel} linked successfully.`);
        }

        router.push(postAuthRedirect.value)
      } catch (err) {
        if (err.code === 'auth/invalid-verification-code' || err.code === 'auth/code-expired') {
          errorMsg.value = 'Invalid or expired verification code.'
        } else {
          errorMsg.value = `Two-factor verification failed: ${err.message}`
        }
      }
      return;
    }

    if (!email.value) {
      errorMsg.value = 'Email is required';
      return;
    }

    const normalized = normalizeEmail(email.value);

    // ---------------- LOGIN ----------------
    if (stage.value === 'login') {
      if (!password.value) {
        errorMsg.value = 'Password required';
        return;
      }

      try {
        // 1. Sign in with Firebase
        const userCredential = await signInWithEmailAndPassword(auth, normalized, password.value);
        await userCredential.user.reload().catch(() => {})
        console.log('firebase email/password sign-in user', {
          email: userCredential.user.email,
          emailVerified: userCredential.user.emailVerified,
          providerData: userCredential.user.providerData,
          uid: userCredential.user.uid,
        })
        if (await blockUntilVerified(
          userCredential.user,
          `Your email (${userCredential.user.email || normalized}) is not verified yet. Please verify it before logging in.`,
        )) {
          return
        }

        const { linkedProviderLabel } = await finalizeFirebaseSignIn(
          userCredential.user,
          normalized,
        );
        
        // 2. Get the Token
        const token = await userCredential.user.getIdToken();
        
        // 3. ✅ FIX 2: Send token in Body (required by backend) AND Header
        const payload = await post('/login', { 
          email: normalized, 
          password: password.value,
          idToken: token,
          tenant_id: getPreferredTenantId(),
        }, token);
        storeUserSession(userCredential.user, token);
        storeBackendAuthContext(payload);

        if (linkedProviderLabel) {
          showToast.success(`${linkedProviderLabel} linked successfully.`);
        }
        
        router.push(postAuthRedirect.value);
      } catch (err) {
        if (err.code === 'auth/multi-factor-auth-required') {
          try {
            await prepareSmsMfaChallenge(err)
          } catch (challengeError) {
            errorMsg.value = challengeError.message || 'Two-factor verification is required.'
          }
          return;
        }

        if (err.code === 'auth/credential-already-in-use') {
          errorMsg.value =
            'That social login is already attached to another Firebase account. Link the providers in Firebase before retrying.';
          return;
        }

        if (err.code === 'ACCOUNT_INACTIVE') {
          if (isInviteAcceptRedirect(postAuthRedirect.value)) {
            showToast.success('Signed in. Complete the invite acceptance to reactivate this account.');
            router.push(postAuthRedirect.value);
            return;
          }

          await signOut(auth).catch(() => {});
          globalThis.localStorage?.clear();
          errorMsg.value =
            err.payload?.details ||
            'This account is inactive. Ask an owner or admin to invite you again.';
          return;
        }

        if (
          err.code === 'auth/user-not-found' ||
          err.code === 'auth/invalid-credential' ||
          err.code === 'auth/invalid-login-credentials'
        ) {
          const methods = await fetchSignInMethodsForEmail(auth, normalized).catch(
            () => [],
          );
          if (methods.length > 0 && !methods.includes('password')) {
            errorMsg.value =
              `This email already uses ${formatSignInMethods(methods)}. ` +
              `Continue with ${formatSignInMethods(methods)} below instead of a password.`;
            return;
          }

          // Auto-switch to signup if user not found (Smart Logic)
          stage.value = 'signup';
          password.value = '';
          confirmPassword.value = '';
          errorMsg.value = 'No account found. Create a password to sign up.';
        } else if (err.code === 'auth/wrong-password') {
          errorMsg.value = 'Incorrect password.';
          showToast.error('Wrong password. Please try again.')
        } else {
          errorMsg.value = `Login failed: ${err.message}`;
        }
      }
    }

    // ---------------- SIGNUP ----------------
    else if (stage.value === 'signup') {
      if (!password.value || !confirmPassword.value) {
        errorMsg.value = 'Password required';
        return;
      }
      if (password.value !== confirmPassword.value) {
        errorMsg.value = 'Passwords do not match';
        return;
      }

      const methods = await fetchSignInMethodsForEmail(auth, normalized);
      if (methods.length > 0) {
        if (methods.includes('password')) {
          clearPendingLink();
          errorMsg.value = 'Email already registered. Please log in.';
          stage.value = 'login';
          return;
        }

        pendingLink.value = createPasswordLinkIntent(
          normalized,
          password.value,
          methods,
        );
        errorMsg.value = describeLinkIntent(pendingLink.value);
        return;
      }

      try {
        // 1. Create User
        const userCredential = await createUserWithEmailAndPassword(auth, normalized, password.value);
        await userCredential.user.reload().catch(() => {})
        console.log('firebase signup user', {
          email: userCredential.user.email,
          emailVerified: userCredential.user.emailVerified,
          providerData: userCredential.user.providerData,
          uid: userCredential.user.uid,
        })
        
        // 2. Get Token
        const token = await userCredential.user.getIdToken();

        // 3. ✅ FIX 3: Send token in Body AND Header
        const payload = await post('/signup', { 
          email: normalized, 
          password: password.value,
          idToken: token
        }, token);
        storeUserSession(userCredential.user, token);
        storeBackendAuthContext(payload);

        clearPendingLink();

        let verificationEmailSent = false
        try {
          await sendSignupVerificationEmail(userCredential.user)
          verificationEmailSent = true
        } catch (verificationError) {
          console.error('Failed to send signup verification email:', verificationError)
        }

        await signOut(auth).catch(() => {})
        showToast.success(
          verificationEmailSent
            ? 'Account created successfully! Please verify your email before logging in.'
            : 'Account created successfully! We could not send the verification email automatically.',
        )
        stage.value = 'login'
        password.value = ''
        confirmPassword.value = ''
        errorMsg.value = verificationEmailSent
          ? 'Verification email sent. Please verify your email before logging in.'
          : 'Account created, but the verification email could not be sent automatically. Use the verification email option after signing in again.'
      } catch (err) {
        if (err.code === 'auth/email-already-in-use') {
          const methods = await fetchSignInMethodsForEmail(auth, normalized).catch(
            () => [],
          );
          if (methods.length > 0 && !methods.includes('password')) {
            pendingLink.value = createPasswordLinkIntent(
              normalized,
              password.value,
              methods,
            );
            errorMsg.value = describeLinkIntent(pendingLink.value);
            return;
          }

          clearPendingLink();
          errorMsg.value = 'Email already in use. Please log in.';
          stage.value = 'login';
        } else if (err.code === 'auth/weak-password') {
          errorMsg.value = 'Password too weak. Use at least 6 characters.';
        } else {
          errorMsg.value = `Signup failed: ${err.message}`;
        }
      }
    }
  } finally {
    loading.value = false;
  }
}

// -----------------------------
// 🔹 FORGOT PASSWORD
// -----------------------------
async function handleForgotPassword() {
  // 1. Use existing helper to clear errors
  clearError(); 

  // 2. Validate Email
  if (!email.value) { 
    errorMsg.value = 'Email is required.'; 
    return; 
  }
  
  // Basic Regex for validation (since isValidEmail wasn't defined)
  const emailRegex = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
  if (!emailRegex.test(email.value)) {
    errorMsg.value = 'Please enter a valid email address.';
    return;
  }

  loading.value = true;

  try {
    // 3. Firebase Call
    await sendPasswordResetEmail(auth, email.value);
    
    // 4. ✅ SHOW TOAST
    showToast.success('Reset link sent! Check your inbox.');
    
    errorMsg.value = ''; // Clear any previous errors

  } catch (err) {
    if (err.code === 'auth/user-not-found') {
      // Security best practice: Don't reveal if user exists, but for now:
      errorMsg.value = 'No account found with this email.';
    } else {
      errorMsg.value = 'Reset failed: ' + err.message;
    }
  } finally {
    loading.value = false;
  }
}


// -----------------------------
// 🔹 LOGOUT (Available via script logic if needed)
// -----------------------------
</script>

<template>
  <div class="flex flex-col justify-center items-start flex-grow px-4 sm:px-6 lg:px-8 w-full">
    
    <!-- FORGOT PASSWORD VIEW -->
    <ForgotPswLayout v-if="stage === 'forgot'" @go-back="stage = 'login'"
      @send-reset="val => { email = val; handleForgotPassword(); }" />

    <!-- MAIN AUTH VIEW -->
    <div v-else class="w-full max-w-[560px] space-y-8 mx-auto">
      
      <!-- HEADER -->
      <div>
        <div>
          <!-- Logo SVG -->
          <svg width="96" height="97" viewBox="0 0 96 97" fill="none" xmlns="http://www.w3.org/2000/svg">
            <path d="M0 48.2921C0 21.7824 21.4903 0.292084 48 0.292084C74.5097 0.292084 96 21.7824 96 48.2921C96 74.8018 74.5097 96.2921 48 96.2921C21.4903 96.2921 0 74.8018 0 48.2921Z" fill="url(#paint0_linear_425_13318)" fill-opacity="0.1" />
            <g filter="url(#filter0_d_425_13318)">
              <path d="M16 48.2921C16 30.619 30.3269 16.2921 48 16.2921C65.6731 16.2921 80 30.619 80 48.2921C80 65.9652 65.6731 80.2921 48 80.2921C30.3269 80.2921 16 65.9652 16 48.2921Z" fill="white" />
              <path d="M48 16.7921C65.397 16.7921 79.5 30.8951 79.5 48.2921C79.5 65.6891 65.397 79.7921 48 79.7921C30.603 79.7921 16.5 65.6891 16.5 48.2921C16.5 30.8951 30.603 16.7921 48 16.7921Z" stroke="#E1E4EA" />
              <path d="M38.4 60.2921C38.4 57.746 39.4115 55.3042 41.2118 53.5038C43.0121 51.7035 45.4539 50.6921 48 50.6921C50.5461 50.6921 52.9879 51.7035 54.7882 53.5038C56.5886 55.3042 57.6 57.746 57.6 60.2921H55.2C55.2 58.3825 54.4415 56.5512 53.0912 55.2009C51.7409 53.8506 49.9096 53.0921 48 53.0921C46.0905 53.0921 44.2591 53.8506 42.9089 55.2009C41.5586 56.5512 40.8 58.3825 40.8 60.2921H38.4ZM48 49.4921C44.022 49.4921 40.8 46.2701 40.8 42.2921C40.8 38.3141 44.022 35.0921 48 35.0921C51.978 35.0921 55.2 38.3141 55.2 42.2921C55.2 46.2701 51.978 49.4921 48 49.4921ZM48 47.0921C50.652 47.0921 52.8 44.9441 52.8 42.2921C52.8 39.6401 50.652 37.4921 48 37.4921C45.348 37.4921 43.2 39.6401 43.2 42.2921C43.2 44.9441 45.348 47.0921 48 47.0921Z" fill="#525866" />
            </g>
            <defs>
              <filter id="filter0_d_425_13318" x="14" y="15.2921" width="68" height="68" filterUnits="userSpaceOnUse" color-interpolation-filters="sRGB">
                <feFlood flood-opacity="0" result="BackgroundImageFix" />
                <feColorMatrix in="SourceAlpha" type="matrix" values="0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 127 0" result="hardAlpha" />
                <feOffset dy="1" />
                <feGaussianBlur stdDeviation="1" />
                <feComposite in2="hardAlpha" operator="out" />
                <feColorMatrix type="matrix" values="0 0 0 0 0.0392157 0 0 0 0 0.0509804 0 0 0 0 0.0784314 0 0 0 0.03 0" />
                <feBlend mode="normal" in2="BackgroundImageFix" result="effect1_dropShadow_425_13318" />
                <feBlend mode="normal" in="SourceGraphic" in2="effect1_dropShadow_425_13318" result="shape" />
              </filter>
              <linearGradient id="paint0_linear_425_13318" x1="48" y1="0.292084" x2="48" y2="96.2921" gradientUnits="userSpaceOnUse">
                <stop stop-color="#717784" />
                <stop offset="1" stop-color="#717784" stop-opacity="0" />
              </linearGradient>
            </defs>
          </svg>
        </div>
        
        <!-- Dynamic Heading -->
        <h5 class="mt-6 text-3xl text-gray-900">
          {{
            stage === 'signup'
              ? 'Create your account'
          : stage === 'mfa'
                ? 'Verify your identity'
                : 'Login to your account'
          }}
        </h5>
        <p class="mt-2 text-sm text-gray-600">
          {{
            stage === 'signup'
              ? 'Enter your details to register.'
              : stage === 'mfa'
                ? 'Enter the code sent to your phone.'
                : 'Enter your details to login.'
          }}
        </p>
      </div>

      <div :id="mfaRecaptchaId" class="absolute left-[-9999px] top-0 h-0 w-0 overflow-hidden" aria-hidden="true"></div>

      <!-- FORM -->
      <form class="mt-8 space-y-6" @submit.prevent="handleAuthSubmit">
        
        <!-- Error Banner -->
        <div v-if="errorMsg" class="p-3 text-sm text-red-600 bg-red-50 border border-red-200 rounded-md text-center">
            {{ errorMsg }}
        </div>

        <div v-if="linkMsg" class="p-3 text-sm text-blue-700 bg-blue-50 border border-blue-200 rounded-md text-center">
            {{ linkMsg }}
        </div>
        
        <!-- EMAIL -->
        <div v-if="stage !== 'mfa'">
          <label class="flex items-center gap-1 text-[14px] leading-[20px] font-medium text-gray-700 font-inter">
            Email Address <span class="text-red-500">*</span>
          </label>
          <div class="relative w-full h-[50px] mt-1">
            <span class="absolute inset-y-0 left-3 flex items-center pointer-events-none text-gray-400">
               <svg width="16" height="13" viewBox="0 0 16 13" fill="none" xmlns="http://www.w3.org/2000/svg"><path d="M1.25 0.0420837H14.75C14.9489 0.0420837 15.1397 0.121101 15.2803 0.261754C15.421 0.402406 15.5 0.593171 15.5 0.792084V11.7921C15.5 11.991 15.421 12.1818 15.2803 12.3224C15.1397 12.4631 14.9489 12.5421 14.75 12.5421H1.25C1.05109 12.5421 0.860322 12.4631 0.71967 12.3224C0.579018 12.1818 0.5 11.991 0.5 11.7921V0.792084C0.5 0.593171 0.579018 0.402406 0.71967 0.261754C0.860322 0.121101 1.05109 0.0420837 1.25 0.0420837ZM14 3.22058L8.054 8.54558L2 3.20408V11.0421H14V3.22058ZM2.38325 1.54208L8.04575 6.53858L13.6265 1.54208H2.38325Z" fill="#99A0AE"/></svg>
            </span>
            <input v-model="email" @input="clearError" type="email" placeholder="hello@alignui.com"
              class="appearance-none block w-full h-full rounded-[10px] border border-gray-300 pl-10 pr-[10px] pt-[15px] pb-[15px] text-gray-900 placeholder-gray-500 focus:outline-none focus:ring-indigo-500 focus:border-indigo-500 sm:text-sm" />
          </div>
        </div>

        <!-- PASSWORD -->
        <div v-if="stage !== 'mfa'">
          <label class="flex items-center gap-1 text-[14px] leading-[20px] font-medium text-gray-700 font-inter">
            {{ stage === 'signup' ? 'Create Password' : 'Password' }} <span class="text-red-500">*</span>
          </label>
          <div class="relative w-full h-[50px] mt-1">
            <span class="absolute inset-y-0 left-3 flex items-center pointer-events-none text-gray-400">
               <svg width="20" height="21" viewBox="0 0 20 21" fill="none" xmlns="http://www.w3.org/2000/svg"><path d="M5.5 7.29208V6.54208C5.5 5.34861 5.97411 4.20402 6.81802 3.3601C7.66193 2.51619 8.80653 2.04208 10 2.04208C11.1935 2.04208 12.3381 2.51619 13.182 3.3601C14.0259 4.20402 14.5 5.34861 14.5 6.54208V7.29208H16C16.1989 7.29208 16.3897 7.3711 16.5303 7.51175C16.671 7.65241 16.75 7.84317 16.75 8.04208V17.0421C16.75 17.241 16.671 17.4318 16.5303 17.5724C16.3897 17.7131 16.1989 17.7921 16 17.7921H4C3.80109 17.7921 3.61032 17.7131 3.46967 17.5724C3.32902 17.4318 3.25 17.241 3.25 17.0421V8.04208C3.25 7.84317 3.32902 7.65241 3.46967 7.51175C3.61032 7.3711 3.80109 7.29208 4 7.29208H5.5ZM15.25 8.79208H4.75V16.2921H15.25V8.79208ZM9.25 13.0911C8.96404 12.926 8.74054 12.6711 8.61418 12.3661C8.48782 12.061 8.46565 11.7228 8.55111 11.4038C8.63657 11.0849 8.82489 10.803 9.08686 10.602C9.34882 10.401 9.6698 10.292 10 10.292C10.3302 10.292 10.6512 10.401 10.9131 10.602C11.1751 10.803 11.3634 11.0849 11.4489 11.4038C11.5344 11.7228 11.5122 12.061 11.3858 12.3661C11.2595 12.6711 11.036 12.926 10.75 13.0911V14.7921H9.25V13.0911ZM7 7.29208H13V6.54208C13 5.74643 12.6839 4.98337 12.1213 4.42076C11.5587 3.85815 10.7956 3.54208 10 3.54208C9.20435 3.54208 8.44129 3.85815 7.87868 4.42076C7.31607 4.98337 7 5.74643 7 6.54208V7.29208Z" fill="#99A0AE"/></svg>
            </span>
            <input v-model="password" @input="clearError" :type="isPasswordVisible ? 'text' : 'password'" placeholder="........"
              class="appearance-none block w-full h-full rounded-[10px] border border-gray-300 pl-10 pr-10 pt-[15px] pb-[15px] text-gray-900 placeholder-gray-500 focus:outline-none focus:ring-indigo-500 focus:border-indigo-500 sm:text-sm" />
            <button type="button" @click="togglePasswordVisibility" class="absolute inset-y-0 right-3 flex items-center text-gray-400 focus:outline-none">
                <svg v-if="!isPasswordVisible" xmlns="http://www.w3.org/2000/svg" class="h-5 w-5" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2"><path stroke-linecap="round" stroke-linejoin="round" d="M15 12a3 3 0 11-6 0 3 3 0 016 0z" /><path stroke-linecap="round" stroke-linejoin="round" d="M2.458 12C3.732 7.943 7.523 5 12 5c4.478 0 8.268 2.943 9.542 7-1.274 4.057-5.064 7-9.542 7-4.477 0-8.268-2.943-9.542-7z" /></svg>
                <svg v-else xmlns="http://www.w3.org/2000/svg" class="h-5 w-5" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2"><path stroke-linecap="round" stroke-linejoin="round" d="M13.875 18.825A10.05 10.05 0 0112 19c-4.477 0-8.268-2.943-9.542-7a9.964 9.964 0 013.64-4.568m3.235-1.462A9.956 9.956 0 0112 5c4.478 0 8.268 2.943 9.542 7a9.968 9.968 0 01-1.357 2.572M15 12a3 3 0 11-6 0 3 3 0 016 0zM3 3l18 18" /></svg>
            </button>
          </div>
        </div>

        <!-- CONFIRM PASSWORD (Signup Only) -->
        <div v-if="stage === 'signup'">
          <label class="flex items-center gap-1 text-[14px] leading-[20px] font-medium text-gray-700 font-inter">
            Confirm Password <span class="text-red-500">*</span>
          </label>
          <div class="relative w-full h-[50px] mt-1">
            <span class="absolute inset-y-0 left-3 flex items-center pointer-events-none text-gray-400">
               <svg width="20" height="21" viewBox="0 0 20 21" fill="none" xmlns="http://www.w3.org/2000/svg"><path d="M5.5 7.29208V6.54208C5.5 5.34861 5.97411 4.20402 6.81802 3.3601C7.66193 2.51619 8.80653 2.04208 10 2.04208C11.1935 2.04208 12.3381 2.51619 13.182 3.3601C14.0259 4.20402 14.5 5.34861 14.5 6.54208V7.29208H16C16.1989 7.29208 16.3897 7.3711 16.5303 7.51175C16.671 7.65241 16.75 7.84317 16.75 8.04208V17.0421C16.75 17.241 16.671 17.4318 16.5303 17.5724C16.3897 17.7131 16.1989 17.7921 16 17.7921H4C3.80109 17.7921 3.61032 17.7131 3.46967 17.5724C3.32902 17.4318 3.25 17.241 3.25 17.0421V8.04208C3.25 7.84317 3.32902 7.65241 3.46967 7.51175C3.61032 7.3711 3.80109 7.29208 4 7.29208H5.5ZM15.25 8.79208H4.75V16.2921H15.25V8.79208ZM9.25 13.0911C8.96404 12.926 8.74054 12.6711 8.61418 12.3661C8.48782 12.061 8.46565 11.7228 8.55111 11.4038C8.63657 11.0849 8.82489 10.803 9.08686 10.602C9.34882 10.401 9.6698 10.292 10 10.292C10.3302 10.292 10.6512 10.401 10.9131 10.602C11.1751 10.803 11.3634 11.0849 11.4489 11.4038C11.5344 11.7228 11.5122 12.061 11.3858 12.3661C11.2595 12.6711 11.036 12.926 10.75 13.0911V14.7921H9.25V13.0911ZM7 7.29208H13V6.54208C13 5.74643 12.6839 4.98337 12.1213 4.42076C11.5587 3.85815 10.7956 3.54208 10 3.54208C9.20435 3.54208 8.44129 3.85815 7.87868 4.42076C7.31607 4.98337 7 5.74643 7 6.54208V7.29208Z" fill="#99A0AE"/></svg>
            </span>
            <input v-model="confirmPassword" @input="clearError" :type="isConfirmPasswordVisible ? 'text' : 'password'" placeholder="........"
              class="appearance-none block w-full h-full rounded-[10px] border border-gray-300 pl-10 pr-10 pt-[15px] pb-[15px] text-gray-900 placeholder-gray-500 focus:outline-none focus:ring-indigo-500 focus:border-indigo-500 sm:text-sm" />
            <button type="button" @click="toggleConfirmPasswordVisibility" class="absolute inset-y-0 right-3 flex items-center text-gray-400 focus:outline-none">
                <svg v-if="!isConfirmPasswordVisible" xmlns="http://www.w3.org/2000/svg" class="h-5 w-5" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2"><path stroke-linecap="round" stroke-linejoin="round" d="M15 12a3 3 0 11-6 0 3 3 0 016 0z" /><path stroke-linecap="round" stroke-linejoin="round" d="M2.458 12C3.732 7.943 7.523 5 12 5c4.478 0 8.268 2.943 9.542 7-1.274 4.057-5.064 7-9.542 7-4.477 0-8.268-2.943-9.542-7z" /></svg>
                <svg v-else xmlns="http://www.w3.org/2000/svg" class="h-5 w-5" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2"><path stroke-linecap="round" stroke-linejoin="round" d="M13.875 18.825A10.05 10.05 0 0112 19c-4.477 0-8.268-2.943-9.542-7a9.964 9.964 0 013.64-4.568m3.235-1.462A9.956 9.956 0 0112 5c4.478 0 8.268 2.943 9.542 7a9.968 9.968 0 01-1.357 2.572M15 12a3 3 0 11-6 0 3 3 0 016 0zM3 3l18 18" /></svg>
            </button>
          </div>
        </div>

        <div v-if="stage === 'mfa'" class="space-y-4">
          <div class="rounded-xl border border-indigo-100 bg-indigo-50 p-4 text-sm text-indigo-700">
            <div class="font-semibold text-indigo-900">{{ mfaChallenge.method }}</div>
            <p class="mt-1">
              {{ mfaChallenge.hint }}
            </p>
            <p v-if="maskedMfaPhoneNumber" class="mt-1 text-xs text-indigo-600">
              Sending to {{ maskedMfaPhoneNumber }}
            </p>
          </div>

          <div>
            <label class="flex items-center gap-1 text-[14px] leading-[20px] font-medium text-gray-700 font-inter">
              Verification Code <span class="text-red-500">*</span>
            </label>
            <input
              v-model="mfaCode"
              @input="clearError"
              type="text"
              inputmode="numeric"
              maxlength="6"
              placeholder="123456"
              class="mt-1 block h-[50px] w-full rounded-[10px] border border-gray-300 px-4 text-gray-900 placeholder-gray-500 focus:border-indigo-500 focus:outline-none focus:ring-indigo-500 sm:text-sm"
            />
          </div>

          <button
            type="button"
            class="text-sm text-[#42489E] hover:underline"
            @click="switchStage('login')"
          >
            Back to login
          </button>
        </div>

        <!-- Forgot Password Link -->
        <div v-if="stage === 'login'" class="flex justify-end text-sm mt-1">
          <button type="button" class="text-[#42489E] hover:underline" @click="stage = 'forgot'; clearError();">
            Forgot Password?
          </button>
        </div>

        <!-- Submit Button -->
        <div class="space-y-4">
          <button type="submit" :disabled="loading"
            class="w-full h-12 flex justify-center items-center py-[14px] px-[10px] border text-sm font-medium rounded-[10px] text-white bg-[#42489E] hover:bg-[#373c89] focus:outline-none focus:ring-2 focus:ring-offset-2 focus:ring-[#42489E]">
             <span v-if="loading">Processing...</span>
             <span v-else>
              {{
                stage === 'signup'
                  ? 'Create an Account'
                  : stage === 'mfa'
                    ? 'Verify Code'
                    : 'Login'
              }}
             </span>
          </button>
        </div>
      </form>

      <!-- 🔹 TOGGLE AUTH STATE & SOCIALS -->
      <div class="mt-4 w-full">
        <div v-if="stage !== 'mfa'" class="flex justify-center text-sm">
          <span v-if="stage === 'login'" class="px-2 text-gray-500">
            Don't have an account?
            <button @click="switchStage('signup')" class="text-[#42489E] hover:underline">Sign Up</button>
          </span>
          <span v-if="stage === 'signup'" class="px-2 text-gray-500">
            Already have an account?
            <button @click="switchStage('login')" class="text-[#42489E] hover:underline">Login</button>
          </span>
        </div>

        <div v-if="stage !== 'mfa'" class="flex justify-center text-sm mt-1 mb-4">
          <span class="px-2 text-gray-500">Or {{ stage === 'login' ? 'login' : 'create account' }} with</span>
        </div>

        <!-- 🔹 SOCIAL BUTTONS -->
        <SocialLogins 
            v-if="stage !== 'mfa'"
            :pending-link="pendingLink"
            @success="clearError"
            @error="(e) => errorMsg = e.message"
            @mfa-required="handleMfaRequired"
            @link-required="handleLinkRequired"
            @link-completed="handleLinkCompleted"
            @clear-link="clearPendingLink"
        />
        
      </div>

    </div>
  </div>
</template>
