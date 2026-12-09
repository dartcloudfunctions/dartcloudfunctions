export const DCF_DOCUMENTATION_URL = 'https://docs.dartcloudfunctions.com'

export const openDcfDocumentation = (
  opener: typeof globalThis.open | undefined = globalThis.open,
) => {
  if (typeof opener !== 'function') return

  opener(DCF_DOCUMENTATION_URL, '_blank', 'noopener,noreferrer')
}
