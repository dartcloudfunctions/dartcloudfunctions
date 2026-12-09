import { describe, expect, test, vi } from 'vitest'
import { DCF_DOCUMENTATION_URL, openDcfDocumentation } from '~/utils/documentation'

describe('documentation link utilities', () => {
  test('uses the public DartCloudFunctions docs domain', () => {
    expect(DCF_DOCUMENTATION_URL).toBe('https://docs.dartcloudfunctions.com')
  })

  test('opens docs in a new isolated tab', () => {
    const open = vi.fn()

    openDcfDocumentation(open)

    expect(open).toHaveBeenCalledWith(
      'https://docs.dartcloudfunctions.com',
      '_blank',
      'noopener,noreferrer',
    )
  })
})
