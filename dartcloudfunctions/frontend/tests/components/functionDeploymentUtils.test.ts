import { beforeEach, describe, expect, test } from 'vitest'
import {
  buildGeneratedDockerfile,
  buildGeneratedFunctionSource,
  buildGeneratedPubspecYaml,
  getFunctionArtifactFiles,
  getStoredFunctionArtifactFiles,
  getStoredRuntimeVersion,
  normalizeStoredRuntimeVersion,
  normalizeFunctionAccessMode,
  normalizeFunctionFileName,
  resolveFunctionArtifactFiles,
  resolveRuntimeVersion,
  saveFunctionArtifactFiles,
  validateFunctionArtifactFiles,
} from '~/utils/functionDeployment'

describe('functionDeployment runtime defaults', () => {
  beforeEach(() => {
    window.localStorage.clear()
  })

  test('builds a Dockerfile from the selected runtime minor version', () => {
    expect(buildGeneratedDockerfile('3.12.2')).toContain('FROM dart:3.12')
    expect(buildGeneratedDockerfile('3.10.0')).toContain('FROM dart:3.10')
  })

  test('targets the normalized Dart entry file in the generated Dockerfile', () => {
    expect(buildGeneratedDockerfile('3.12.2', 'function.dart')).toContain(
      'CMD ["dart", "run", "function.dart"]',
    )
    expect(buildGeneratedDockerfile('3.12.2', 'custom-script.txt')).toContain(
      'CMD ["dart", "run", "custom-script.dart"]',
    )
    expect(normalizeFunctionFileName('nested/path/handler')).toBe(
      'handler.dart',
    )
  })

  test('builds pubspec yaml from the selected runtime window', () => {
    const pubspec = buildGeneratedPubspecYaml('Test Func', '3.12.2')

    expect(pubspec).toContain('name: test_func')
    expect(pubspec).toContain('sdk: ">=3.12.2 <3.13.0"')
  })

  test('prefers current runtimeVersion storage and falls back to runtime', () => {
    window.localStorage.setItem('runtime', '3.12.2')
    window.localStorage.setItem('runtimeVersion', '3.12.3')

    expect(getStoredRuntimeVersion()).toBe('3.12.3')

    window.localStorage.removeItem('runtimeVersion')
    expect(getStoredRuntimeVersion()).toBe('3.12.2')
  })

  test('ignores stale cached runtimes unless explicitly selected', () => {
    window.localStorage.setItem('runtime', '3.11.0')
    window.localStorage.setItem('runtimeVersion', '3.10.0')

    expect(getStoredRuntimeVersion()).toBe('3.12.2')
    expect(resolveRuntimeVersion('3.11.0')).toBe('3.11.0')
  })

  test('normalizes stored runtimes against the current minimum', () => {
    expect(normalizeStoredRuntimeVersion('3.11.0')).toBe('')
    expect(normalizeStoredRuntimeVersion('3.12.2')).toBe('3.12.2')
    expect(normalizeStoredRuntimeVersion('3.12.1', '3.12.1')).toBe(
      '3.12.1',
    )
  })

  test('falls back to the default runtime when the input is not a version', () => {
    window.localStorage.setItem('runtime', 'dart')

    expect(resolveRuntimeVersion('')).toBe('3.12.2')
    expect(buildGeneratedDockerfile('dart')).toContain('FROM dart:3.12')
  })

  test('uses trigger type as the function access mode source of truth', () => {
    expect(normalizeFunctionAccessMode('private', 'public')).toBe('public')
    expect(normalizeFunctionAccessMode('public', 'private')).toBe('private')
    expect(normalizeFunctionAccessMode('', '')).toBe('private')
  })

  test('builds an HTTP-ready Dart function template', () => {
    const source = buildGeneratedFunctionSource()

    expect(source).toContain("Platform.environment['PORT']")
    expect(source).toContain('HttpServer.bind')
    expect(source).toContain('jsonEncode')
  })

  test('extracts artifacts from the selected function record', () => {
    const artifacts = getFunctionArtifactFiles({
      code_file: 'void main() {}',
      docker_file: 'FROM dart:stable',
      pubspec_yaml: 'name: fn\nenvironment:\n  sdk: ">=3.12.2 <3.13.0"',
    })

    expect(artifacts).toEqual({
      code: 'void main() {}',
      docker: 'FROM dart:stable',
      yaml: 'name: fn\nenvironment:\n  sdk: ">=3.12.2 <3.13.0"',
    })
  })

  test('validates complete persisted artifacts', () => {
    expect(
      validateFunctionArtifactFiles({
        code: 'void main() {}',
        docker: 'FROM dart:stable',
        yaml: 'name: fn\nenvironment:\n  sdk: ">=3.12.2 <3.13.0"',
      }),
    ).toBe('')

    expect(
      validateFunctionArtifactFiles({
        code: 'void main() {}',
        docker: 'COPY . .',
        yaml: 'name: fn\nenvironment:\n  sdk: ">=3.12.2 <3.13.0"',
      }),
    ).toBe('Dockerfile must start with FROM.')
  })

  test('falls back to cached artifacts for the matching function id', () => {
    saveFunctionArtifactFiles('fn-123', {
      code: 'void main() => print("cached");',
      docker: 'FROM dart:stable',
      yaml: 'name: fn\nenvironment:\n  sdk: ">=3.12.2 <3.13.0"',
    })

    expect(getStoredFunctionArtifactFiles('fn-123').code).toContain('cached')

    expect(resolveFunctionArtifactFiles({ id: 'fn-123' })).toEqual({
      code: 'void main() => print("cached");',
      docker: 'FROM dart:stable',
      yaml: 'name: fn\nenvironment:\n  sdk: ">=3.12.2 <3.13.0"',
      names: {},
    })
  })

  test('can prefer cached edit artifacts over stale function-record artifacts', () => {
    saveFunctionArtifactFiles('fn-stale', {
      code: 'void main() => print("latest");',
      docker: 'FROM dart:3.12',
      yaml: 'name: fn\nenvironment:\n  sdk: ">=3.12.2 <3.13.0"',
    })

    const artifacts = resolveFunctionArtifactFiles(
      {
        id: 'fn-stale',
        code_file: 'void main() => print("old");',
        docker_file: 'FROM dart:3.11',
        pubspec_yaml: 'name: fn\nenvironment:\n  sdk: ">=3.11.0 <4.0.0"',
      },
      { preferStored: true },
    )

    expect(artifacts).toEqual({
      code: 'void main() => print("latest");',
      docker: 'FROM dart:3.12',
      yaml: 'name: fn\nenvironment:\n  sdk: ">=3.12.2 <3.13.0"',
      names: {},
    })
  })

  test('keeps persisted artifacts when cached edit artifacts are incomplete', () => {
    saveFunctionArtifactFiles('fn-incomplete-cache', {
      code: 'void main() => print("cached");',
      docker: '',
      yaml: 'name: fn\nenvironment:\n  sdk: ">=3.12.2 <3.13.0"',
    })

    const artifacts = resolveFunctionArtifactFiles(
      {
        id: 'fn-incomplete-cache',
        code_file: 'void main() => print("persisted");',
        docker_file: 'FROM dart:3.12',
        pubspec_yaml: 'name: fn\nenvironment:\n  sdk: ">=3.12.2 <3.13.0"',
      },
      { preferStored: true },
    )

    expect(artifacts.code).toContain('persisted')
    expect(artifacts.docker).toBe('FROM dart:3.12')
  })
})
