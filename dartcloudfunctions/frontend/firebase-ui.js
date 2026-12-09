import firebase from "https://www.gstatic.com/firebasejs/compat/11.20.0/firebase-app.js";
import "https://www.gstatic.com/firebasejs/compat/9.20.0/firebase-auth.js";
import * as firebaseui from "https://www.gstatic.com/firebasejs/ui/6.0.1/firebase-ui-auth.js";
import { auth } from "./plugins/firebase.client.js";

// FirebaseUI configuration
const uiConfig = {
  signInSuccessUrl: "/", // Redirect URL after successful login
  signInOptions: [
    firebase.auth.GoogleAuthProvider.PROVIDER_ID,
    firebase.auth.GithubAuthProvider.PROVIDER_ID,
    firebase.auth.MicrosoftAuthProvider.PROVIDER_ID,
    firebase.auth.AppleAuthProvider.PROVIDER_ID,
    firebase.auth.EmailAuthProvider.PROVIDER_ID,
  ],
  tosUrl: "/terms-of-service", // Terms of Service URL
  privacyPolicyUrl: "/privacy-policy", // Privacy Policy URL
};

// Initialize and render FirebaseUI
const ui = new firebaseui.auth.AuthUI(auth);
ui.start("#firebaseui-auth-container", uiConfig);
