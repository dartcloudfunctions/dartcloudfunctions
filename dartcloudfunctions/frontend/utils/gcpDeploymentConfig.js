export const DEFAULT_GCP_NAMESPACE = 'default'
export const DEFAULT_GCP_RUNTIME_TARGET = 'cloud_run'

const readString = (source, keys) => {
  for (const key of keys) {
    const value = source?.[key]?.toString().trim()
    if (value) return value
  }
  return ''
}

const normalizeRuntimeTarget = (source) => {
  const runtimeTarget = readString(source, ['runtimeTarget', 'runtime_target'])
    .toLowerCase()
    .replaceAll('-', '_')

  if (!runtimeTarget) return ''
  if (runtimeTarget === 'cloudrun') return DEFAULT_GCP_RUNTIME_TARGET
  if (runtimeTarget === 'gke') return 'gke'
  if (runtimeTarget === DEFAULT_GCP_RUNTIME_TARGET) return DEFAULT_GCP_RUNTIME_TARGET
  return runtimeTarget
}

const isAllowedRuntimeTarget = (runtimeTarget, { allowGke = false } = {}) => {
  if (runtimeTarget === DEFAULT_GCP_RUNTIME_TARGET) return true
  if (runtimeTarget === 'gke') return allowGke
  return false
}

export const normalizeGcpDeploymentConfig = (source = {}) => {
  const bucketName = readString(source, ['bucketName'])
  const region = readString(source, ['region'])
  const artifactRepository = readString(source, ['artifactRepository'])
  const serviceName = readString(source, ['serviceName', 'service_name'])
  const namespace = readString(source, ['namespace']) || DEFAULT_GCP_NAMESPACE

  return {
    configured: source?.configured === true && Boolean(bucketName),

    bucketName,
    containerName: bucketName, // 🔥 FIX

    region,
    artifactRepository,
    runtimeTarget: normalizeRuntimeTarget(source),
    serviceName,
    namespace,
  }
}

export const isCompleteGcpDeploymentConfig = (config = {}, options = {}) => {
  const normalized = normalizeGcpDeploymentConfig({
    ...config,
    configured: true,
  })
  const hasCommonFields = Boolean(
    normalized.bucketName?.trim() &&
    normalized.region?.trim() &&
    normalized.artifactRepository?.trim(),
  )

  if (!hasCommonFields) return false
  if (!isAllowedRuntimeTarget(normalized.runtimeTarget, options)) return false

  if (normalized.runtimeTarget === 'gke') {
    return Boolean((normalized.namespace || DEFAULT_GCP_NAMESPACE).trim())
  }

  return true
}

export const buildGcpDeploymentTarget = (config = {}, functionId = '', options = {}) => {
  const normalized = normalizeGcpDeploymentConfig({
    ...config,
    configured: true,
  })

  const id = functionId?.toString().trim()

  const deploymentName = readString(config, ['deploymentName']) || (id ? `dcf-${id}` : '')

  const containerName = readString(config, ['containerName']) || normalized.containerName // 🔥 FIX

  if (!normalized.runtimeTarget) {
    throw new Error('GCP runtimeTarget is required')
  }

  if (!isAllowedRuntimeTarget(normalized.runtimeTarget, options)) {
    throw new Error('Selected GCP runtimeTarget is not allowed for this plan')
  }

  if (normalized.runtimeTarget === 'gke') {
    return {
      runtimeTarget: 'gke',
      region: normalized.region,
      artifactRepository: normalized.artifactRepository,
      serviceName: normalized.serviceName || deploymentName,
      namespace: normalized.namespace || DEFAULT_GCP_NAMESPACE,
      deploymentName,
      containerName,
    }
  }

  return {
    runtimeTarget: 'cloud_run',
    region: normalized.region,
    artifactRepository: normalized.artifactRepository,
    serviceName: normalized.serviceName || deploymentName,
  }
}
