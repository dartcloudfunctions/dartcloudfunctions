import {
  getMultiFactorResolver,
  multiFactor,
  PhoneAuthProvider,
  PhoneMultiFactorGenerator,
  RecaptchaVerifier,
} from 'firebase/auth'

const DEFAULT_HINT = 'Enter the 6-digit code sent to your phone.'
const DEFAULT_METHOD = 'SMS verification'

function maskPhoneNumber(phoneNumber: string) {
  const digits = phoneNumber.replace(/\D/g, '')
  if (!digits) return ''
  if (digits.length <= 4) return digits
  return `${'*'.repeat(Math.max(0, digits.length - 2))}${digits.slice(-2)}`
}

function getPhoneHint(resolver: any) {
  const hints = resolver?.hints || []
  return (
    hints.find((hint: any) => hint?.factorId === PhoneMultiFactorGenerator.FACTOR_ID) ||
    hints[0] ||
    null
  )
}

function getVerifierContainer(containerIdOrEl: string | HTMLElement) {
  if (typeof containerIdOrEl === 'string') {
    const el = globalThis.document?.getElementById(containerIdOrEl)
    if (!el) {
      throw new Error(`Missing reCAPTCHA container: #${containerIdOrEl}`)
    }
    return el
  }

  if (!containerIdOrEl) {
    throw new Error('Missing reCAPTCHA container.')
  }

  return containerIdOrEl
}

export function useMfa(auth: any) {
  let recaptchaVerifier: RecaptchaVerifier | null = null

  function getPhoneAuthProvider() {
    return new PhoneAuthProvider(auth)
  }

  async function getRecaptchaVerifier(containerIdOrEl: string | HTMLElement) {
    if (typeof window === 'undefined') {
      throw new Error('reCAPTCHA can only be initialized in the browser.')
    }

    if (recaptchaVerifier) {
      return recaptchaVerifier
    }

    const container = getVerifierContainer(containerIdOrEl)
    recaptchaVerifier = new RecaptchaVerifier(auth, container, {
      size: 'invisible',
    })

    await recaptchaVerifier.render()
    return recaptchaVerifier
  }

  function clearRecaptchaVerifier() {
    try {
      recaptchaVerifier?.clear()
    } catch (_) {}
    recaptchaVerifier = null
  }

  function createSmsSignInChallenge(error: any) {
    const resolver = getMultiFactorResolver(auth, error)
    const hint = getPhoneHint(resolver)

    if (!hint) {
      throw new Error('This account requires MFA, but no SMS factor was found.')
    }

    const phoneNumber = hint.phoneNumber || ''

    return {
      resolver,
      hint,
      verificationId: '',
      phoneNumber,
      method: DEFAULT_METHOD,
      hintText: phoneNumber
        ? `We will send a code to ${maskPhoneNumber(phoneNumber)}.`
        : DEFAULT_HINT,
    }
  }

  async function sendSmsForSignIn(challenge: any, containerIdOrEl: string | HTMLElement) {
    if (!challenge?.resolver) {
      throw new Error('Missing MFA challenge state.')
    }

    const verifier = await getRecaptchaVerifier(containerIdOrEl)
    const hint = challenge.hint || getPhoneHint(challenge.resolver)

    if (!hint) {
      throw new Error('This account does not have an SMS MFA hint.')
    }

    return await getPhoneAuthProvider().verifyPhoneNumber(
      {
        multiFactorHint: hint,
        session: challenge.resolver.session,
      },
      verifier,
    )
  }

  async function resolveSmsSignIn(challenge: any, verificationId: string, otp: string) {
    if (!challenge?.resolver || !verificationId) {
      throw new Error('Missing MFA challenge state.')
    }

    const credential = PhoneAuthProvider.credential(verificationId, otp.trim())
    const assertion = PhoneMultiFactorGenerator.assertion(credential)
    return challenge.resolver.resolveSignIn(assertion)
  }

  async function startSmsEnrollment(
    user: any,
    phoneNumber: string,
    containerIdOrEl: string | HTMLElement,
    issuer = DEFAULT_METHOD,
  ) {
    if (!phoneNumber?.trim()) {
      throw new Error('Phone number is required for SMS enrollment.')
    }

    const verifier = await getRecaptchaVerifier(containerIdOrEl)
    const session = await multiFactor(user).getSession()
    const verificationId = await getPhoneAuthProvider().verifyPhoneNumber(
      {
        phoneNumber: phoneNumber.trim(),
        session,
      },
      verifier,
    )

    return {
      session,
      verificationId,
      phoneNumber: phoneNumber.trim(),
      issuer,
      method: DEFAULT_METHOD,
      hintText: `We sent a verification code to ${maskPhoneNumber(phoneNumber.trim())}.`,
    }
  }

  async function completeSmsEnrollment(
    user: any,
    verificationId: string,
    otp: string,
    displayName = DEFAULT_METHOD,
  ) {
    if (!verificationId) {
      throw new Error('Missing SMS verification identifier.')
    }

    const credential = PhoneAuthProvider.credential(verificationId, otp.trim())
    const assertion = PhoneMultiFactorGenerator.assertion(credential)
    return multiFactor(user).enroll(assertion, displayName)
  }

  function listSmsFactors(user: any) {
    if (!user) {
      return []
    }

    return (multiFactor(user).enrolledFactors || []).filter(
      (factor: any) => factor?.factorId === PhoneMultiFactorGenerator.FACTOR_ID,
    )
  }

  async function unenrollSmsFactor(user: any, factorUid: string) {
    if (!factorUid) {
      throw new Error('Missing MFA factor identifier.')
    }

    return multiFactor(user).unenroll(factorUid)
  }

  async function disableAllSmsFactors(user: any) {
    const factors = listSmsFactors(user)
    for (const factor of factors) {
      await unenrollSmsFactor(user, factor.uid)
    }
    return factors.length
  }

  return {
    DEFAULT_HINT,
    DEFAULT_METHOD,
    createSmsSignInChallenge,
    sendSmsForSignIn,
    resolveSmsSignIn,
    startSmsEnrollment,
    completeSmsEnrollment,
    listSmsFactors,
    unenrollSmsFactor,
    disableAllSmsFactors,
    getRecaptchaVerifier,
    clearRecaptchaVerifier,
  }
}
