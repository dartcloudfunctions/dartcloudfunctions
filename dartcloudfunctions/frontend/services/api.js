import { getDeviceHeaders } from '~/utils/deviceInfo'
import { useApiBaseUrl } from '../composables/useApiBaseUrl'

const getBackendUrl = () => useApiBaseUrl()

const loginUser = async (firebaseToken) => {
  const response = await fetch(`${getBackendUrl()}/login`, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      Authorization: `Bearer ${firebaseToken}`,
      ...getDeviceHeaders(),
    },
  });
  return response.json();
};

const signupUser = async (firebaseToken) => {
  const response = await fetch(`${getBackendUrl()}/signup`, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      Authorization: `Bearer ${firebaseToken}`,
      ...getDeviceHeaders(),
    },
  });
  return response.json();
};

// Logout User
const logoutUser = async (firebaseToken) => {
  const response = await fetch(`${getBackendUrl()}/logout`, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      Authorization: `Bearer ${firebaseToken}`,
      ...getDeviceHeaders(),
    },
  });
  return response.json();
};

// Featurebase SSO
const featurebaseSSO = async (firebaseToken) => {
  const response = await fetch(`${getBackendUrl()}/featurebase-sso`, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      Authorization: `Bearer ${firebaseToken}`,
      ...getDeviceHeaders(),
    },
  });
  return response.json();
};

// Handles Authentication (Login → Fallback to Signup)
const handleAuthenticatedUser = async (firebaseToken) => {
  try {
    const loginResponse = await loginUser(firebaseToken);
    console.log("Login Response:", loginResponse);

    if (loginResponse.error === "user_not_found") {
      console.log("User not found, attempting signup...");
      const signupResponse = await signupUser(firebaseToken);
      console.log("Signup Response:", signupResponse);
      return signupResponse;
    }

    return loginResponse;
  } catch (error) {
    console.error("Error during authentication:", error);
    throw error;
  }
};

export { handleAuthenticatedUser, logoutUser, featurebaseSSO };
