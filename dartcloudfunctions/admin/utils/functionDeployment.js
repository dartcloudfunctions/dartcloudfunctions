import axios from 'axios'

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

export const resolveDeploymentProvider = async ({
  apiBaseUrl,
  projectId,
  idToken,
  preferredProvider,
}) => {
  const normalizedPreferred = normalizeProvider(preferredProvider)

  try {
    const response = await axios.get(
      `${apiBaseUrl}/projects/${projectId}/integrations`,
      {
        headers: buildHeaders(idToken),
      },
    )

    const integrations = extractIntegrations(response.data)
    const connectedProviders = integrations
      .filter(
        (integration) =>
          integration?.status?.toString().toLowerCase() === 'connected',
      )
      .map((integration) => normalizeProvider(integration?.provider))
      .filter(Boolean)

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
    'No connected cloud integration was found for this project. Connect AWS, Azure, or GCP before deploying.',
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
  const payload = {
    project_id: projectId,
    name: functionName,
    description,
    access_management: access || triggerType || 'private',
    trigger_type: triggerType || 'public',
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
    apiBaseUrl,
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
    apiBaseUrl,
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
    `${apiBaseUrl}/projects/${projectId}/deployments`,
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
