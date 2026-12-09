import { v4 as uuidv4 } from 'uuid'
import Bowser from 'bowser'
import Cookies from 'js-cookie'

// ─── Constants ───────────────────────────────────────────────
const DEVICE_ID_COOKIE = 'dcf_device_id'
const COOKIE_EXPIRY_DAYS = 365

// ─── Device ID (UUID persisted in cookie) ────────────────────
const getOrCreateDeviceId = () => {
  let deviceId = Cookies.get(DEVICE_ID_COOKIE)
  if (!deviceId) {
    deviceId = uuidv4()
    Cookies.set(DEVICE_ID_COOKIE, deviceId, { expires: COOKIE_EXPIRY_DAYS })
  }
  return deviceId
}

// ─── Device Name (browser + OS) ─────────────────────────────
const getDeviceName = () => {
  if (typeof window === 'undefined') return 'Unknown Device'

  // Helper to dynamically override DevTools spoofing on Desktop hardware
  const getTrueOS = (detectedOS) => {
    const isDesktopHardware = navigator.platform && (
      navigator.platform.includes('Win') || 
      navigator.platform.includes('Mac') || 
      navigator.platform.includes('Linux x86_64')
    ) && navigator.platform !== 'Linux armv8l'

    if (isDesktopHardware) {
      if (navigator.platform.includes('Win')) return 'Windows'
      if (navigator.platform.includes('Mac')) return 'macOS'
      if (navigator.platform.includes('Linux x86_64')) return 'Linux'
    }
    
    return detectedOS
  }

  // Prefer the modern Client Hints API if available
  if (navigator.userAgentData) {
    try {
      const brands = navigator.userAgentData.brands
      // Browse brands and safely find the real one by filtering out GREASE characters 'Not A(Brand' / 'Not:A-Brand' / 'Chromium'
      const realBrand = brands.find(b => 
        !b.brand.includes('Not') && 
        !b.brand.includes('Brand') && 
        b.brand !== 'Chromium'
      ) || brands[brands.length - 1]
      
      const browserName = realBrand ? realBrand.brand : 'Unknown Browser'
      const osName = getTrueOS(navigator.userAgentData.platform || 'Unknown OS')
      return `${browserName} on ${osName}`
    } catch (err) {
      console.warn('Error reading userAgentData:', err)
    }
  }

  // Fallback to traditional user-agent parsing
  try {
    const browser = Bowser.getParser(navigator.userAgent)
    const browserName = browser.getBrowserName() || 'Unknown Browser'
    const osName = getTrueOS(browser.getOSName() || 'Unknown OS')
    
    // Safety check just in case Bowser reads 'Unknown Browser' on Android
    if (browserName === 'Unknown Browser' && navigator.userAgent.includes('Chrome')) {
      return `Chrome on ${osName}`
    }
    return `${browserName} on ${osName}`
  } catch {
    return 'Unknown Device'
  }
}

// ─── Device Type (desktop / mobile / tablet) ─────────────────
const getDeviceType = () => {
  if (typeof window === 'undefined') return 'desktop'

  // Helper to determine if DevTools is spoofing a mobile device on Desktop hardware
  const isSpoofedDesktop = navigator.platform && (
    navigator.platform.includes('Win') || 
    navigator.platform.includes('Mac') || 
    navigator.platform.includes('Linux x86_64')
  ) && navigator.platform !== 'Linux armv8l'

  if (isSpoofedDesktop) return 'desktop'

  // Prefer the modern Client Hints API if available
  if (navigator.userAgentData) {
    return navigator.userAgentData.mobile ? 'mobile' : 'desktop'
  }

  // Fallback to traditional user-agent parsing
  try {
    const browser = Bowser.getParser(navigator.userAgent)
    const platformType = browser.getPlatformType(true) // lowercase
    if (['mobile', 'tablet'].includes(platformType)) return platformType
    return 'desktop'
  } catch {
    return 'desktop'
  }
}

// ─── Public API ──────────────────────────────────────────────
let logged = false

/**
 * Returns the three device headers as a plain object.
 * Safe to call on every request — the device ID is cached in a cookie.
 */
export const getDeviceHeaders = () => {
  const headers = {
    'x-client-device-id': getOrCreateDeviceId(),
    'x-device-name': getDeviceName(),
    'x-device-type': getDeviceType(),
  }

  if (typeof window !== 'undefined' && !logged) {
    console.log('📱 Sending device headers:', headers)
    logged = true
  }

  return headers
}
