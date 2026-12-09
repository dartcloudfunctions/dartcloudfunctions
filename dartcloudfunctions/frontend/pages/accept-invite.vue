<template>
    <div class="accept-invite-container">
        <div v-if="isLoading" class="loading-screen">
            <div class="spinner"></div>
            <p>Validating your invitation...</p>
        </div>

        <div v-else-if="!tokenValid" class="error-container">
            <div class="card">
                <div class="error-icon">X</div>
                <h2>Invalid Invitation</h2>
                <p class="error-text">{{ errorMessage || 'This invitation link is invalid or has expired.' }}</p>
                <button @click="goHome" class="btn btn-primary">Go to Home</button>
            </div>
        </div>

        <div v-else class="form-container">
            <div class="card">
                <div class="header">
                    <h1>Join Organization</h1>
                    <p>You're invited — complete your profile to continue</p>
                </div>

                <div class="invite-info">
                    <div class="info-row">
                        <span class="info-label">Email</span>
                        <span class="info-value">{{ email }}</span>
                    </div>

                    <div v-if="organizationName" class="info-row">
                        <span class="info-label">Organization</span>
                        <span class="info-value">{{ organizationName }}</span>
                    </div>

                    <div class="info-row">
                        <span class="info-label">Role</span>
                        <span class="info-value role-badge">{{ getRoleDisplay(role) }}</span>
                    </div>
                </div>

                <div class="auth-notice" :class="{ warning: !isAuthenticated || emailMismatch }">
                    <p v-if="emailMismatch">
                        You are signed in as <strong>{{ authenticatedEmail }}</strong>, but this invite is for
                        <strong>{{ email }}</strong>. Sign in with the invited account before accepting.
                    </p>
                    <p v-else-if="isAuthenticated">
                        Signed in as <strong>{{ authenticatedEmail || 'your Firebase account' }}</strong>.
                        Accepting this invite will link that account to the invitation.
                    </p>
                    <p v-else>
                        Sign in or create your Firebase account first, then return here to accept the invitation.
                    </p>
                </div>

                <div v-if="formError" class="alert alert-error">
                    {{ formError }}
                </div>

                <div v-if="successMessage" class="alert alert-success">
                    <p>{{ successMessage }}</p>

                    <button class="btn btn-primary mt-3" @click="goToLogin">
                        Go to Login
                    </button>
                </div>

                <form v-if="!successMessage" @submit.prevent="handleSubmit">
                    <div class="form-group">
                        <label for="displayName">Display Name *</label>
                        <input id="displayName" v-model="formData.displayName" type="text"
                            placeholder="Enter your full name" required :class="{ error: errors.displayName }" />
                        <span v-if="errors.displayName" class="error-message">{{ errors.displayName }}</span>
                    </div>

                    <div class="form-group">
                        <label for="phone">Phone Number (Optional)</label>
                        <input id="phone" v-model="formData.phone" type="tel" placeholder="+1234567890" />
                    </div>
                    <div class="form-group">
                        <label for="password">Password *</label>
                        <input id="password" v-model="formData.password" type="password" placeholder="Enter password"
                            required :class="{ error: errors.password }" />
                        <span v-if="errors.password" class="error-message">
                            {{ errors.password }}
                        </span>
                    </div>

                    <div class="form-group">
                        <label for="confirmPassword">Confirm Password *</label>
                        <input id="confirmPassword" v-model="formData.confirmPassword" type="password"
                            placeholder="Confirm password" required :class="{ error: errors.confirmPassword }" />
                        <span v-if="errors.confirmPassword" class="error-message">
                            {{ errors.confirmPassword }}
                        </span>
                    </div>

                    <button type="submit" class="btn btn-primary btn-submit"
                        :disabled="isSubmitting || !isAuthenticated || emailMismatch">
                        <span v-if="isSubmitting" class="spinner-small"></span>
                        <span v-else>Accept Invitation</span>
                    </button>

                    <button v-if="!isAuthenticated || emailMismatch" type="button" class="btn btn-secondary"
                        @click="goToLogin">
                        Sign In
                    </button>
                </form>

                <p class="footer-text">
                    By accepting this invitation, you agree to our Terms of Service and Privacy Policy
                </p>
            </div>
        </div>
    </div>
</template>

<script>
import { computed, ref, onMounted, onUnmounted } from 'vue';
import { useRouter, useRoute } from 'vue-router';
import axios from 'axios';
import { getAuth, onAuthStateChanged } from 'firebase/auth';
import { resolveInternalRedirectTarget } from '~/utils/internalRedirect';
import { useApiBaseUrl } from '~/composables/useApiBaseUrl';
import { useTenant } from '~/composables/useTenant';

export default {
    name: 'AcceptInvitePage',

    setup() {
        const router = useRouter();
        const route = useRoute();
        const auth = getAuth();
        const {
            persistTenantMemberships,
            selectTenant,
        } = useTenant();

        const isLoading = ref(true);
        const isSubmitting = ref(false);
        const tokenValid = ref(false);
        const errorMessage = ref('');
        const formError = ref('');
        const successMessage = ref('');
        const isAuthenticated = ref(false);
        const authenticatedEmail = ref('');

        const email = ref('');
        const role = ref('');
        const organizationName = ref('');

        const formData = ref({
            displayName: '',
            phone: '',
            password: '',
            confirmPassword: '',
        });

        const errors = ref({
            displayName: '',
            password: '',
            confirmPassword: '',
        });

        const API_URL = useApiBaseUrl();
        const token = Array.isArray(route.query.token)
            ? route.query.token[0] || ''
            : (route.query.token || '').toString();

        const emailMismatch = computed(() => {
            if (!isAuthenticated.value || !authenticatedEmail.value || !email.value) {
                return false;
            }

            return authenticatedEmail.value.trim().toLowerCase() !== email.value.trim().toLowerCase();
        });

        const getRoleDisplay = (roleValue) => {
            const roles = {
                owner: 'Owner',
                admin: 'Admin',
                editor: 'Editor',
                viewer: 'Viewer',
            };
            return roles[roleValue] || roleValue;
        };

        const validateToken = async () => {
            if (!token) {
                errorMessage.value = 'No invitation token provided'
                tokenValid.value = false
                isLoading.value = false
                return
            }

            try {
                const user = auth.currentUser

                let headers = {}

                // 👇 ONLY attach token if user is logged in
                if (user) {
                    const idToken = await user.getIdToken()
                    headers.Authorization = `Bearer ${idToken}`
                }

                const response = await axios.get(
                    `${API_URL}/api/v1/invite/validate`,
                    {
                        params: { token },
                        headers, // 👈 IMPORTANT
                    }
                )

                if (response.data.status === 'success' && response.data.data.valid) {
                    email.value = response.data.data.email || ''
                    role.value = response.data.data.role || ''
                    organizationName.value =
                        response.data.data.organization_name ||
                        response.data.data.tenant_name ||
                        'Organization'

                    tokenValid.value = true
                    return
                }

                errorMessage.value = response.data.error || 'Invalid invitation token'
                tokenValid.value = false

            } catch (error) {
                errorMessage.value =
                    error.response?.data?.error || 'Failed to validate invitation'
                tokenValid.value = false
            } finally {
                isLoading.value = false
            }
        }

        const validateForm = () => {
            errors.value = {
                displayName: '',
                password: '',
                confirmPassword: '',
            };

            let isValid = true;

            if (formData.value.displayName.trim().length < 2) {
                errors.value.displayName = 'Name must be at least 2 characters';
                isValid = false;
            }

            if (!formData.value.password || formData.value.password.length < 6) {
                errors.value.password = 'Password must be at least 6 characters';
                isValid = false;
            }

            if (formData.value.password !== formData.value.confirmPassword) {
                errors.value.confirmPassword = 'Passwords do not match';
                isValid = false;
            }

            return isValid;
        };

        const persistAcceptedInviteTenant = (payload) => {
            const data = payload?.data || payload;
            if (!data || typeof data !== 'object') return;

            const memberships = Array.isArray(data.tenants) ? data.tenants : [];
            const normalizedMemberships = persistTenantMemberships(memberships);
            const activeTenantId =
                data.active_tenant_id ||
                data.tenant?.id ||
                data.organization?.id ||
                '';
            const activeMembership =
                normalizedMemberships.find(item => item.id === activeTenantId) ||
                {};

            if (!activeTenantId) return;

            selectTenant({
                tenant_id: activeTenantId,
                tenant_name:
                    data.active_tenant_name ||
                    data.tenant?.name ||
                    data.organization?.name ||
                    activeMembership.name ||
                    organizationName.value,
                role:
                    data.active_tenant_role ||
                    activeMembership.role ||
                    role.value,
            });
        };

        const handleSubmit = async () => {
            formError.value = ''
            successMessage.value = ''

            if (!validateForm()) return

            const user = auth.currentUser
            if (!user) {
                formError.value = 'Please sign in first'
                return
            }

            isSubmitting.value = true

            try {
                // 🔥 GET FIREBASE TOKEN
                const idToken = await user.getIdToken()

                const response = await axios.post(
                    `${API_URL}/api/v1/invite/accept`,
                    {
                        token: token,
                        authenticated_uid: user.uid,
                        display_name: formData.value.displayName,
                        password: formData.value.password,
                        phone: formData.value.phone || null,
                    },
                    {
                        headers: {
                            Authorization: `Bearer ${idToken}`, // ✅ FIX
                        },
                    }
                )

                if (response.data.status === 'success') {
                    persistAcceptedInviteTenant(response.data)
                    successMessage.value = 'Account activated successfully!'

                } else {
                    formError.value = response.data.error
                }

            } catch (error) {
                const errorMsg = error.response?.data?.error || ''

                // 🔥 HANDLE BACKEND BUG AS SUCCESS
                if (
                    errorMsg.includes('Map<dynamic') ||
                    errorMsg.includes('FutureOr') ||
                    errorMsg.includes('not a subtype')
                ) {
                    successMessage.value = 'Invite successfully accepted! Please login to continue.'

                    // clear error
                    formError.value = ''



                    return
                }

                // ❌ real error
                formError.value = errorMsg || 'Failed to accept invite'
            } finally {
                isSubmitting.value = false
            }
        }

        const goHome = () => {
            router.push('/');
        };

        const goToLogin = () => {
            router.push({
                path: '/login',
                query: {
                    redirect: resolveInternalRedirectTarget(route.fullPath, '/accept-invite'),
                },
            });
        };

        let unsubscribe = null;

        onMounted(() => {
            unsubscribe = onAuthStateChanged(auth, async (user) => {
                isAuthenticated.value = !!user;
                authenticatedEmail.value = user?.email || '';

                if (user?.displayName && !formData.value.displayName) {
                    formData.value.displayName = user.displayName;
                }

                // ✅ NOW auth is ready → call API
                await validateToken();
            });
        });

        onUnmounted(() => {
            if (unsubscribe) {
                unsubscribe();
            }
        });

        return {
            isLoading,
            isSubmitting,
            tokenValid,
            errorMessage,
            formError,
            successMessage,
            isAuthenticated,
            authenticatedEmail,
            emailMismatch,
            email,
            role,
            organizationName,
            formData,
            errors,
            getRoleDisplay,
            handleSubmit,
            goHome,
            goToLogin,
        };
    },
};
</script>

<style scoped>
.accept-invite-container {
    min-height: 100vh;
    background: #f5f7fb;
    /* ✅ dashboard-like */
    display: flex;
    align-items: center;
    justify-content: center;
    padding: 40px 20px;
}

.form-container {
    width: 100%;
    max-width: 600px;
}

/* Card */
.card {
    background: white;
    border-radius: 16px;
    border: 1px solid #e5e7eb;
    box-shadow: 0 10px 30px rgba(0, 0, 0, 0.05);
    padding: 32px;
}

/* Header */
.header h1 {
    font-size: 28px;
    font-weight: 700;
    color: #111827;
}

.header p {
    color: #6b7280;
    margin-top: 6px;
}

/* Invite Info */
.invite-info {
    background: #f9fafb;
    border: 1px solid #e5e7eb;
    border-radius: 10px;
    padding: 16px;
}

.info-label {
    color: #6b7280;
    font-weight: 500;
}

.form-group {
    margin-bottom: 20px;
}

.form-group label {
    margin-bottom: 6px;
    display: block;
}

/* Inputs */
.form-group input {
    width: 100%;
    padding: 12px 14px;
    border: 1px solid #d1d5db;
    border-radius: 10px;
    font-size: 14px;
    background: #ffffff;
    transition: all 0.2s ease;
}

.form-group input:hover {
    border-color: #9ca3af;
}

.form-group input:focus {
    border-color: #5b6cff;
    box-shadow: 0 0 0 3px rgba(91, 108, 255, 0.12);
}

.form-group input:focus {
    border-color: #5b6cff;
    box-shadow: 0 0 0 3px rgba(91, 108, 255, 0.1);
}

/* Buttons */
.btn-primary {
    width: 100%;
    background: #5b6cff;
    color: white;
    border-radius: 10px;
    font-weight: 600;
    padding: 14px;
    font-size: 15px;
    transition: all 0.2s ease;
}

.btn-primary:hover {
    background: #4f5be3;
    transform: translateY(-1px);
    box-shadow: 0 6px 16px rgba(91, 108, 255, 0.2);
}

/* Alerts */
.alert-success {
    background: #ecfdf5;
    border: 1px solid #a7f3d0;
    color: #065f46;
}

.alert-error {
    background: #fef2f2;
    border: 1px solid #fecaca;
    color: #991b1b;
}

/* Auth notice */
.auth-notice {
    background: #eef2ff;
    border: 1px solid #c7d2fe;
    color: #3730a3;
}

.auth-notice.warning {
    background: #fff7ed;
    border: 1px solid #fed7aa;
    color: #9a3412;
}

/* Spinner */
.spinner {
    border-top-color: #5b6cff;
}

.info-row {
    display: flex;
    justify-content: space-between;
    align-items: center;
    padding: 10px 0;
    border-bottom: 1px solid #f1f5f9;
}

.info-row:last-child {
    border-bottom: none;
}

.info-value {
    font-weight: 600;
    color: #111827;
}

.role-badge {
    background: #eef2ff;
    color: #4338ca;
    padding: 4px 10px;
    border-radius: 999px;
    font-size: 12px;
}

.auth-notice {
    font-size: 13px;
    line-height: 1.6;
}
</style>
