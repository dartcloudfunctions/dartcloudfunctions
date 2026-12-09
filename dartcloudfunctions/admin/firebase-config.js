import { initializeApp } from 'firebase/app';
import { 
  getAuth, 
  GoogleAuthProvider, 
  GithubAuthProvider, 
  OAuthProvider 
} from 'firebase/auth';

const firebaseConfig = {
  apiKey: "AIzaSyCFBvyR_yOifkM2rZh6DrEfhVK7SkQAPKA",
  authDomain: "dartcloudfunctions-prod.firebaseapp.com",
  projectId: "dartcloudfunctions-prod",
  storageBucket: "dartcloudfunctions-prod.firebasestorage.app",
  messagingSenderId: "89272998512",
  appId: "1:89272998512:web:b35918adc07df388b072b5",
  measurementId: "G-XVGFB42MQ8"
};

const app = initializeApp(firebaseConfig);

export const auth = getAuth(app);

export const googleProvider = new GoogleAuthProvider();
export const githubProvider = new GithubAuthProvider();
export const oidcProvider = new OAuthProvider('oidc.oidc.aortem-workspace');