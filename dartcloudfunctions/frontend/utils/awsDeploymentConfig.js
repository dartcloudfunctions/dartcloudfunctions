const readString = (source, keys) => {
  for (const key of keys) {
    const value = source?.[key]?.toString().trim()
    if (value) return value
  }
  return ''
}

export const normalizeAwsDeploymentConfig = (source = {}) => {
  const bucketName = readString(source, ['bucketName', 'bucket_name', 'bucket'])
  const region = readString(source, ['region', 'aws_region'])
  const roleArn = readString(source, ['roleArn', 'role_arn', 'awsRoleArn'])
  const codebuildProject = readString(source, [
    'codebuildProject',
    'codebuild_project',
  ])
  const ecrRepositoryUri = readString(source, [
    'ecrRepositoryUri',
    'ecr_repository_uri',
  ])
  const lambdaExecutionRoleArn = readString(source, [
    'lambdaExecutionRoleArn',
    'lambda_execution_role_arn',
  ])

  return {
    configured:
      source?.configured === true &&
      Boolean(
        bucketName &&
          region &&
          roleArn &&
          codebuildProject &&
          ecrRepositoryUri &&
          lambdaExecutionRoleArn,
      ),
    bucketName,
    region,
    roleArn,
    codebuildProject,
    ecrRepositoryUri,
    lambdaExecutionRoleArn,
  }
}

export const missingAwsDeploymentConfigFields = (config = {}) => {
  const normalized = normalizeAwsDeploymentConfig(config)
  const missing = []

  if (!normalized.configured) missing.push('configured')
  if (!normalized.bucketName) missing.push('bucketName')
  if (!normalized.region) missing.push('region')
  if (!normalized.roleArn) missing.push('roleArn')
  if (!normalized.codebuildProject) missing.push('codebuildProject')
  if (!normalized.ecrRepositoryUri) missing.push('ecrRepositoryUri')
  if (!normalized.lambdaExecutionRoleArn) {
    missing.push('lambdaExecutionRoleArn')
  }

  return missing
}

export const isCompleteAwsDeploymentConfig = (config = {}) =>
  missingAwsDeploymentConfigFields(config).length === 0

export const buildAwsDeploymentTarget = (config = {}) => {
  const normalized = normalizeAwsDeploymentConfig(config)
  const missing = missingAwsDeploymentConfigFields(normalized)

  if (missing.length) {
    throw new Error(
      `AWS deployment config missing required fields: ${missing.join(', ')}`,
    )
  }

  return {
    region: normalized.region,
    bucketName: normalized.bucketName,
    roleArn: normalized.roleArn,
    codebuildProject: normalized.codebuildProject,
    ecrRepositoryUri: normalized.ecrRepositoryUri,
    lambdaExecutionRoleArn: normalized.lambdaExecutionRoleArn,
  }
}
