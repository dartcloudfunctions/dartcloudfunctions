import axios from 'axios'
import {
  filterAllowedProviders,
  isProviderAllowedForCurrentPlan,
  providerLabel,
} from './providerEntitlements'

const SUPPORTED_PROVIDERS = ['azure', 'aws', 'gcp']
const DEFAULT_DART_RUNTIME_VERSION = '3.12.2'
const DEFAULT_DART_ENTRY_FILE = 'main.dart'
const DEFAULT_DOCKER_FILE_NAME = 'Dockerfile'
const DEFAULT_PUBSPEC_FILE_NAME = 'pubspec.yaml'

const ensureBearerToken = (idToken = '') => {
  const trimmed = idToken.toString().trim()
  if (!trimmed) return ''
  return trimmed.startsWith('Bearer ') ? trimmed : `Bearer ${trimmed}`
}

const buildHeaders = (idToken) => ({
  Authorization: ensureBearerToken(idToken),
  'Content-Type': 'application/json',
})

const normalizeProvider = (value = '') => {
  const normalized = value.toString().trim().toLowerCase()
  return SUPPORTED_PROVIDERS.includes(normalized) ? normalized : null
}

export const normalizeFunctionAccessMode = (access = '', triggerType = '') => {
  const normalize = (value = '') => {
    const normalized = value.toString().trim().toLowerCase().replaceAll('-', '_')
    if (['public', 'unauthenticated', 'allow_unauthenticated'].includes(normalized)) {
      return 'public'
    }
    if (
      [
        'private',
        'authenticated',
        'require_authentication',
        'no_allow_unauthenticated',
      ].includes(normalized)
    ) {
      return 'private'
    }
    return ''
  }

  return normalize(triggerType) || normalize(access) || 'private'
}

const sanitizePubspecName = (functionName = '') => {
  const sanitized = functionName
    .toString()
    .trim()
    .toLowerCase()
    .replace(/[^a-z0-9_]+/g, '_')
    .replace(/^_+|_+$/g, '')
    .replace(/_+/g, '_')

  if (!sanitized) {
    return 'dcf_function'
  }

  if (!/^[a-z]/.test(sanitized)) {
    return `fn_${sanitized}`
  }

  return sanitized
}

const extractIntegrations = (payload) => {
  if (Array.isArray(payload)) return payload
  if (Array.isArray(payload?.integrations)) return payload.integrations
  if (Array.isArray(payload?.data?.integrations)) {
    return payload.data.integrations
  }
  if (Array.isArray(payload?.data)) return payload.data
  return []
}

const extractFunctionRecord = (payload) => {
  if (!payload || typeof payload !== 'object') return null
  if (payload.id) return payload
  if (payload.data && typeof payload.data === 'object') {
    return extractFunctionRecord(payload.data)
  }
  return null
}

const getStoredProjectIdFromFunction = (record) =>
  record?.projectId || record?.project_id || ''

const createClientRequestId = (functionId = '') => {
  const randomValue =
    globalThis.crypto?.randomUUID?.() ||
    `${Date.now()}-${Math.random().toString(36).slice(2, 10)}`
  const suffix = functionId || randomValue
  return `deploy-${new Date().toISOString()}-${suffix}`
}

export const normalizeRuntimeVersion = (value = '') => {
  const trimmed = value.toString().trim()
  const match = /^(\d+)\.(\d+)(?:\.(\d+))?$/.exec(trimmed)
  if (!match) {
    return ''
  }

  const major = Number.parseInt(match[1], 10)
  const minor = Number.parseInt(match[2], 10)
  const patch = Number.parseInt(match[3] ?? '0', 10)
  return `${major}.${minor}.${patch}`
}

const compareRuntimeVersions = (left = '', right = '') => {
  const leftVersion = normalizeRuntimeVersion(left)
  const rightVersion = normalizeRuntimeVersion(right)
  if (!leftVersion || !rightVersion) {
    return 0
  }

  const leftParts = leftVersion
    .split('.')
    .map((part) => Number.parseInt(part, 10))
  const rightParts = rightVersion
    .split('.')
    .map((part) => Number.parseInt(part, 10))

  for (let index = 0; index < leftParts.length; index += 1) {
    if (leftParts[index] !== rightParts[index]) {
      return leftParts[index] > rightParts[index] ? 1 : -1
    }
  }

  return 0
}

export const normalizeStoredRuntimeVersion = (
  value = '',
  minimumVersion = DEFAULT_DART_RUNTIME_VERSION,
) => {
  const normalized = normalizeRuntimeVersion(value)
  if (!normalized) {
    return ''
  }

  return compareRuntimeVersions(normalized, minimumVersion) >= 0
    ? normalized
    : ''
}

export const getStoredRuntimeVersion = () => {
  return (
    normalizeStoredRuntimeVersion(
      globalThis.localStorage?.getItem('runtimeVersion') || '',
    ) ||
    normalizeStoredRuntimeVersion(
      globalThis.localStorage?.getItem('runtime') || '',
    ) ||
    DEFAULT_DART_RUNTIME_VERSION
  )
}

export const resolveRuntimeVersion = (runtime = '') => {
  return normalizeRuntimeVersion(runtime) || getStoredRuntimeVersion()
}

export const normalizeFunctionFileName = (value = '') => {
  const trimmed = value.toString().trim()
  if (!trimmed) {
    return DEFAULT_DART_ENTRY_FILE
  }

  const rawFileName = trimmed.split(/[\\/]/).pop()?.split('?')[0].split('#')[0]
  const baseName = rawFileName?.replace(/\.[^.]+$/, '') || 'main'
  const sanitizedBaseName =
    baseName.replace(/[^a-zA-Z0-9._-]+/g, '_').replace(/^_+|_+$/g, '') ||
    'main'

  return `${sanitizedBaseName}.dart`
}

const buildRuntimeImageTag = (runtimeVersion = '') => {
  const resolvedRuntime = resolveRuntimeVersion(runtimeVersion)
  const [major, minor] = resolvedRuntime.split('.')
  return `${major}.${minor}`
}

const buildRuntimeSdkConstraint = (runtimeVersion = '') => {
  const resolvedRuntime = resolveRuntimeVersion(runtimeVersion)
  const [majorText, minorText, patchText] = resolvedRuntime.split('.')
  const major = Number.parseInt(majorText, 10)
  const minor = Number.parseInt(minorText, 10)
  const patch = Number.parseInt(patchText, 10)
  return `>=${major}.${minor}.${patch} <${major}.${minor + 1}.0`
}

export const buildGeneratedDockerfile = (
  runtimeVersion = '',
  entryFileName = '',
) => {
  return `FROM dart:${buildRuntimeImageTag(runtimeVersion)}

WORKDIR /app

COPY pubspec.yaml .
RUN dart pub get

COPY . .

EXPOSE 8080

CMD ["dart", "run", "${normalizeFunctionFileName(entryFileName)}"]`
}

export const buildGeneratedFunctionSource = () => {
  return `import 'dart:convert';
import 'dart:io';

Future<void> main() async {
  final port = int.parse(Platform.environment['PORT'] ?? '8080');
  final server = await HttpServer.bind(InternetAddress.anyIPv4, port);

  await for (final request in server) {
    request.response.statusCode = HttpStatus.ok;
    request.response.headers.contentType = ContentType.json;
    request.response.write(
      jsonEncode({
        'status': 'ok',
        'message': 'Hello from Dart Cloud Function',
        'method': request.method,
        'path': request.uri.path,
      }),
    );
    await request.response.close();
  }
}
`
}

export const buildGeneratedPubspecYaml = (
  functionName = '',
  runtimeVersion = '',
) => {
  const packageName = sanitizePubspecName(functionName)
  return `name: ${packageName}
description: Generated by Dart Cloud Functions
publish_to: "none"
environment:
  sdk: "${buildRuntimeSdkConstraint(runtimeVersion)}"
dependencies:
  shelf: ^1.4.0
`
}

export const getStoredFunctionRecord = (projectId = '') => {
  try {
    const raw = globalThis.localStorage?.getItem('function_created')
    if (!raw) return null

    const parsed = JSON.parse(raw)
    const functionRecord = extractFunctionRecord(parsed)
    if (!functionRecord?.id) return null

    if (projectId) {
      const storedProjectId = getStoredProjectIdFromFunction(functionRecord)
      if (storedProjectId && storedProjectId !== projectId) {
        return null
      }
    }

    return functionRecord
  } catch {
    return null
  }
}

const FUNCTION_ARTIFACTS_STORAGE_KEY = 'function_artifacts_by_id'

const normalizeFunctionId = (functionId = '') => functionId?.toString?.().trim?.() || ''

const readFunctionArtifactStore = () => {
  try {
    const raw = globalThis.localStorage?.getItem(FUNCTION_ARTIFACTS_STORAGE_KEY)
    if (!raw) return {}

    const parsed = JSON.parse(raw)
    return parsed && typeof parsed === 'object' ? parsed : {}
  } catch {
    return {}
  }
}

const writeFunctionArtifactStore = (store = {}) => {
  globalThis.localStorage?.setItem(
    FUNCTION_ARTIFACTS_STORAGE_KEY,
    JSON.stringify(store),
  )
}

export const extractRequestErrorMessage = (
  error,
  fallback = 'Request failed.',
) => {
  return (
    error?.response?.data?.error?.message ||
    error?.response?.data?.message ||
    error?.response?.data?.error ||
    error?.message ||
    fallback
  )
}

const pickString = (values = []) => {
  for (const value of values) {
    if (typeof value === 'string' && value.trim()) {
      return value
    }
  }

  return ''
}

export const getFunctionArtifactFiles = (functionRecord = {}) => {
  const artifactFiles = functionRecord?.artifactFiles || functionRecord?.artifact_files || {}
  const metadata = functionRecord?.metadata || {}
  const metadataArtifactFiles = metadata?.artifactFiles || metadata?.artifact_files || {}

  return {
    code: pickString([
      functionRecord?.code_file,
      functionRecord?.codeFile,
      artifactFiles?.code_file,
      artifactFiles?.codeFile,
      metadata?.code_file,
      metadata?.codeFile,
      metadataArtifactFiles?.code_file,
      metadataArtifactFiles?.codeFile,
    ]),
    docker: pickString([
      functionRecord?.docker_file,
      functionRecord?.dockerFile,
      functionRecord?.dockerfile,
      artifactFiles?.docker_file,
      artifactFiles?.dockerFile,
      artifactFiles?.dockerfile,
      metadata?.docker_file,
      metadata?.dockerFile,
      metadata?.dockerfile,
      metadataArtifactFiles?.docker_file,
      metadataArtifactFiles?.dockerFile,
      metadataArtifactFiles?.dockerfile,
    ]),
    yaml: pickString([
      functionRecord?.pubspec_yaml,
      functionRecord?.pubspecYaml,
      functionRecord?.yaml_file,
      artifactFiles?.pubspec_yaml,
      artifactFiles?.pubspecYaml,
      artifactFiles?.yaml_file,
      artifactFiles?.yamlFile,
      metadata?.pubspec_yaml,
      metadata?.pubspecYaml,
      metadata?.yaml_file,
      metadataArtifactFiles?.pubspec_yaml,
      metadataArtifactFiles?.pubspecYaml,
      metadataArtifactFiles?.yaml_file,
      metadataArtifactFiles?.yamlFile,
    ]),
  }
}

export const getStoredFunctionArtifactFiles = (functionId = '') => {
  const normalizedId = normalizeFunctionId(functionId)
  if (!normalizedId) {
    return { code: '', docker: '', yaml: '', names: {} }
  }

  const store = readFunctionArtifactStore()
  const entry = store[normalizedId] || {}

  return {
    code: pickString([entry.code]),
    docker: pickString([entry.docker]),
    yaml: pickString([entry.yaml]),
    names: entry.names && typeof entry.names === 'object' ? entry.names : {},
  }
}

export const saveFunctionArtifactFiles = (
  functionId = '',
  { code = '', docker = '', yaml = '', names = {} } = {},
) => {
  const normalizedId = normalizeFunctionId(functionId)
  if (!normalizedId) return

  const store = readFunctionArtifactStore()
  store[normalizedId] = {
    code: code || '',
    docker: docker || '',
    yaml: yaml || '',
    names: names && typeof names === 'object' ? names : {},
    updatedAt: new Date().toISOString(),
  }
  writeFunctionArtifactStore(store)
}

const hasCompleteArtifactFiles = ({ code = '', docker = '', yaml = '' } = {}) =>
  Boolean(code?.trim?.() && docker?.trim?.() && yaml?.trim?.())

export const resolveFunctionArtifactFiles = (
  functionRecord = {},
  { preferStored = false } = {},
) => {
  const persisted = getFunctionArtifactFiles(functionRecord)
  const stored = getStoredFunctionArtifactFiles(functionRecord?.id)
  const primary =
    preferStored && hasCompleteArtifactFiles(stored) ? stored : persisted
  const fallback = primary === stored ? persisted : stored

  return {
    code: pickString([primary.code, fallback.code]),
    docker: pickString([primary.docker, fallback.docker]),
    yaml: pickString([primary.yaml, fallback.yaml]),
    names: {
      ...(stored.names || {}),
    },
  }
}

export const hydrateFunctionArtifactsFromDeployment = async ({
  apiBaseUrl,
  deploymentApiBaseUrl,
  projectId,
  deploymentId,
  functionId,
  idToken,
} = {}) => {
  const effectiveApiBaseUrl = deploymentApiBaseUrl || apiBaseUrl
  if (!effectiveApiBaseUrl || !projectId || !deploymentId || !functionId || !idToken) {
    return { code: '', docker: '', yaml: '', names: {} }
  }

  const response = await axios.get(
    `${effectiveApiBaseUrl}/projects/${projectId}/deployments/${deploymentId}`,
    {
      headers: buildHeaders(idToken),
    },
  )

  const deployment = response.data?.deployment || response.data?.data || {}
  const resolved = getFunctionArtifactFiles(deployment)

  if (resolved.code || resolved.docker || resolved.yaml) {
    saveFunctionArtifactFiles(functionId, resolved)
  }

  return {
    code: resolved.code || '',
    docker: resolved.docker || '',
    yaml: resolved.yaml || '',
    names: resolved.names || {},
  }
}

export const validateFunctionArtifactFiles = ({ code, docker, yaml } = {}) => {
  if (!code?.trim()) return 'Function code is missing.'
  if (!docker?.trim()) return 'Dockerfile is missing.'
  if (!docker.trim().startsWith('FROM')) return 'Dockerfile must start with FROM.'
  if (!yaml?.trim()) return 'pubspec.yaml is missing.'
  if (!yaml.includes('environment:') || !yaml.includes('sdk:')) {
    return 'Invalid pubspec.yaml: missing environment or sdk.'
  }

  return ''
}

export const resolveDeploymentProvider = async ({
  apiBaseUrl,
  projectId,
  idToken,
  preferredProvider,
}) => {
  const normalizedPreferred = normalizeProvider(preferredProvider)
  if (
    normalizedPreferred &&
    !isProviderAllowedForCurrentPlan(normalizedPreferred)
  ) {
    throw new Error(
      `${providerLabel(normalizedPreferred)} is not available for the current subscription plan.`,
    )
  }

  try {
    const response = await axios.get(
      `${apiBaseUrl}/projects/${projectId}/integrations`,
      {
        headers: buildHeaders(idToken),
      },
    )

    const integrations = extractIntegrations(response.data)
    const connectedProviders = filterAllowedProviders(
      integrations
        .filter(
          (integration) =>
            integration?.status?.toString().toLowerCase() === 'connected',
        )
        .map((integration) => normalizeProvider(integration?.provider)),
    )

    if (
      normalizedPreferred &&
      connectedProviders.includes(normalizedPreferred)
    ) {
      return normalizedPreferred
    }

    if (!connectedProviders.length && normalizedPreferred) {
      return normalizedPreferred
    }

    if (connectedProviders.length === 1) {
      return connectedProviders[0]
    }

    if (connectedProviders.length > 1) {
      throw new Error(
        'Multiple cloud integrations are connected for this project. Select the intended provider before deploying.',
      )
    }
  } catch (error) {
    if (normalizedPreferred) {
      return normalizedPreferred
    }

    throw new Error(
      extractRequestErrorMessage(
        error,
        'Unable to determine the connected deployment provider for this project.',
      ),
    )
  }

  throw new Error(
    'No allowed cloud integration was found for this project. Connect AWS, Azure, or GCP before deploying.',
  )
}

export const upsertFunctionDraft = async ({
  apiBaseUrl,
  idToken,
  projectId,
  existingFunctionId,
  functionName,
  description,
  access,
  triggerType,
  runtime,
  uploadedFunctionContent,
  uploadedDockerContent,
  pubspecYaml,
}) => {
  const accessMode = normalizeFunctionAccessMode(access, triggerType)
  const payload = {
    project_id: projectId,
    name: functionName,
    description,
    access_management: accessMode,
    trigger_type: accessMode,
    runtime: runtime || 'dart',
    pubspec_yaml: pubspecYaml,
    code_file: uploadedFunctionContent,
    docker_file: uploadedDockerContent,
  }

  const headers = buildHeaders(idToken)

  if (existingFunctionId) {
    try {
      const updateResponse = await axios.put(
        `${apiBaseUrl}/functions/update`,
        {
          id: existingFunctionId,
          ...payload,
        },
        { headers },
      )

      return extractFunctionRecord(updateResponse.data)
    } catch (error) {
      if (error?.response?.status !== 404) {
        throw error
      }
    }
  }

  const createResponse = await axios.post(
    `${apiBaseUrl}/functions`,
    payload,
    { headers },
  )

  return extractFunctionRecord(createResponse.data)
}

export const startFunctionDeployment = async ({
  apiBaseUrl,
  deploymentApiBaseUrl,
  idToken,
  projectId,
  functionName,
  description,
  access,
  triggerType,
  runtime,
  uploadedFunctionContent,
  uploadedDockerContent,
  pubspecYaml,
  preferredProvider,
  existingFunctionId,
}) => {
  const effectiveDeploymentApiBaseUrl = deploymentApiBaseUrl || apiBaseUrl
  const resolvedRuntime = resolveRuntimeVersion(runtime)
  const storedEntryFileName =
    globalThis.localStorage?.getItem('uploadedFunctionName') ||
    DEFAULT_DART_ENTRY_FILE
  const resolvedDockerContent =
    uploadedDockerContent ||
    buildGeneratedDockerfile(resolvedRuntime, storedEntryFileName)
  const resolvedPubspecYaml =
    pubspecYaml || buildGeneratedPubspecYaml(functionName, resolvedRuntime)

  if (!globalThis.localStorage?.getItem('uploadedDockerName')) {
    globalThis.localStorage?.setItem(
      'uploadedDockerName',
      DEFAULT_DOCKER_FILE_NAME,
    )
  }
  if (!globalThis.localStorage?.getItem('uploadedYamlName')) {
    globalThis.localStorage?.setItem('uploadedYamlName', DEFAULT_PUBSPEC_FILE_NAME)
  }

  const functionRecord = await upsertFunctionDraft({
    apiBaseUrl: effectiveDeploymentApiBaseUrl,
    idToken,
    projectId,
    existingFunctionId,
    functionName,
    description,
    access,
    triggerType,
    runtime: resolvedRuntime,
    uploadedFunctionContent,
    uploadedDockerContent: resolvedDockerContent,
    pubspecYaml: resolvedPubspecYaml,
  })

  if (!functionRecord?.id) {
    throw new Error(
      'The function draft was saved, but no function id was returned.',
    )
  }

  const provider = await resolveDeploymentProvider({
    apiBaseUrl: effectiveDeploymentApiBaseUrl,
    projectId,
    idToken,
    preferredProvider,
  })

  const deploymentPayload = {
    functionId: functionRecord.id,
    provider,
    clientRequestId: createClientRequestId(functionRecord.id),
    artifactFiles: {
      code_file: uploadedFunctionContent,
      docker_file: resolvedDockerContent,
      pubspec_yaml: resolvedPubspecYaml,
    },
  }

  const deploymentResponse = await axios.post(
    `${effectiveDeploymentApiBaseUrl}/projects/${projectId}/deployments`,
    deploymentPayload,
    {
      headers: buildHeaders(idToken),
    },
  )

  return {
    functionRecord,
    deployment: deploymentResponse.data,
    provider,
    dockerFile: resolvedDockerContent,
    pubspecYaml: resolvedPubspecYaml,
    runtime: resolvedRuntime,
  }
}
