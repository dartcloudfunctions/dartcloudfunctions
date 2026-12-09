import { describe, expect, test } from 'vitest'
import {
  buildAwsDeploymentTarget,
  isCompleteAwsDeploymentConfig,
  missingAwsDeploymentConfigFields,
  normalizeAwsDeploymentConfig,
} from '~/utils/awsDeploymentConfig'

describe('AWS deployment config', () => {
  test('normalizes backend AWS config response into a deployment config', () => {
    const config = normalizeAwsDeploymentConfig({
      configured: true,
      bucketName: 'dcf-aws-bucket-2',
      region: 'us-east-1',
      roleArn: 'arn:aws:iam::123456789012:role/dcf-gke-role',
      codebuildProject: 'dcf-lambda-build',
      ecrRepositoryUri:
        '123456789012.dkr.ecr.us-east-1.amazonaws.com/dcf-lambda-repo',
      lambdaExecutionRoleArn:
        'arn:aws:iam::123456789012:role/lambda-execution-role',
    })

    expect(config).toEqual({
      configured: true,
      bucketName: 'dcf-aws-bucket-2',
      region: 'us-east-1',
      roleArn: 'arn:aws:iam::123456789012:role/dcf-gke-role',
      codebuildProject: 'dcf-lambda-build',
      ecrRepositoryUri:
        '123456789012.dkr.ecr.us-east-1.amazonaws.com/dcf-lambda-repo',
      lambdaExecutionRoleArn:
        'arn:aws:iam::123456789012:role/lambda-execution-role',
    })
    expect(isCompleteAwsDeploymentConfig(config)).toBe(true)
  })

  test('supports persisted snake_case AWS config keys', () => {
    expect(
      buildAwsDeploymentTarget({
        configured: true,
        bucket_name: 'dcf-aws-bucket-2',
        aws_region: 'us-east-1',
        role_arn: 'arn:aws:iam::123456789012:role/dcf-gke-role',
        codebuild_project: 'dcf-lambda-build',
        ecr_repository_uri:
          '123456789012.dkr.ecr.us-east-1.amazonaws.com/dcf-lambda-repo',
        lambda_execution_role_arn:
          'arn:aws:iam::123456789012:role/lambda-execution-role',
      }),
    ).toEqual({
      bucketName: 'dcf-aws-bucket-2',
      region: 'us-east-1',
      roleArn: 'arn:aws:iam::123456789012:role/dcf-gke-role',
      codebuildProject: 'dcf-lambda-build',
      ecrRepositoryUri:
        '123456789012.dkr.ecr.us-east-1.amazonaws.com/dcf-lambda-repo',
      lambdaExecutionRoleArn:
        'arn:aws:iam::123456789012:role/lambda-execution-role',
    })
  })

  test('detects incomplete AWS runtime config before deployment', () => {
    const config = {
      configured: false,
      bucketName: 'dcf-aws-bucket-2',
      region: 'us-east-1',
      roleArn: 'arn:aws:iam::123456789012:role/dcf-gke-role',
    }

    expect(isCompleteAwsDeploymentConfig(config)).toBe(false)
    expect(missingAwsDeploymentConfigFields(config)).toEqual([
      'configured',
      'codebuildProject',
      'ecrRepositoryUri',
      'lambdaExecutionRoleArn',
    ])
    expect(() => buildAwsDeploymentTarget(config)).toThrow(
      'AWS deployment config missing required fields',
    )
  })
})
