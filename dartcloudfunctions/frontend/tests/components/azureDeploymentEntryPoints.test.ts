import { readFileSync } from 'node:fs'
import { dirname, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'
import { describe, expect, test } from 'vitest'

const frontendRoot = resolve(
  dirname(fileURLToPath(import.meta.url)),
  '../..',
)

const readFrontendFile = (relativePath) =>
  readFileSync(resolve(frontendRoot, relativePath), 'utf8')

const expectAzureBranchBeforeUnsupportedFallback = (source) => {
  const azureBranchIndex = source.indexOf("provider === 'azure'")
  const unsupportedProviderIndex = source.indexOf(
    'Unsupported provider',
    azureBranchIndex,
  )

  expect(azureBranchIndex).toBeGreaterThan(-1)
  expect(unsupportedProviderIndex).toBeGreaterThan(azureBranchIndex)
}

describe('Azure deployment entry points', () => {
  test('allows Azure from the function details deployment flow', () => {
    const source = readFrontendFile(
      'components/enterprise/FunctionDetails.vue',
    )

    expectAzureBranchBeforeUnsupportedFallback(source)
    expect(source).toContain("} else if (provider === 'azure') {")
    expect(source).toContain('config = {}')
  })

  test('allows Azure from the function table redeploy flow', () => {
    const source = readFrontendFile(
      'components/enterprise/EntFuctiontable.vue',
    )

    expectAzureBranchBeforeUnsupportedFallback(source)
    expect(source).toContain("} else if (provider === 'azure') {")
    expect(source).toContain('target = {}')
  })
})
