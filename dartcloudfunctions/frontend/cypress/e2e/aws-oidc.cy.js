const projectId = 'project-aws-e2e'
const bucketName = 'dcf-aws-e2e-bucket'
const codebuildProject = 'dcf-lambda-build'
const ecrRepositoryUri =
  '123456789012.dkr.ecr.us-east-1.amazonaws.com/dcf-lambda-repo'
const lambdaExecutionRoleArn =
  'arn:aws:iam::123456789012:role/lambda-execution-role'

const project = {
  id: projectId,
  project_name: 'AWS OIDC E2E Project',
}

const functionRecord = {
  id: 'fn-aws-deploy-smoke',
  name: 'aws-deploy-smoke',
  description: 'AWS deployment payload smoke test',
  access_management: 'public',
  trigger_type: 'public',
  status: 'succeeded',
  latest_deployment_id: 'dep-existing-aws',
  latest_deployment_status: 'succeeded',
  last_change_by: 'workspaceagent@aortem.io',
  created_at: '2026-05-14T20:00:00.000Z',
  code_file: 'void main() { print("hello aws"); }',
  docker_file: 'FROM dart:stable\nCOPY . /app\nWORKDIR /app',
  pubspec_yaml: 'name: aws_deploy_smoke\nenvironment:\n  sdk: ">=3.0.0 <4.0.0"',
}

const seedEnterpriseSession = (win) => {
  win.localStorage.setItem('idToken', 'cypress-id-token')
  win.localStorage.setItem('userEmail', 'workspaceagent@aortem.io')
  win.localStorage.setItem('current_organization', 'qa-org')
  win.localStorage.setItem('organization_name', 'qa-org')
  win.localStorage.setItem('activeTenantId', 'tenant-aws-e2e')
  win.localStorage.setItem('project_created', JSON.stringify(project))
  win.localStorage.setItem(
    'backendAuthContext',
    JSON.stringify({
      active_tenant_id: 'tenant-aws-e2e',
      active_tenant_name: 'qa-org',
      subscription: {
        plan: 'enterprise',
        status: 'active',
      },
      tenants: [
        {
          tenant_id: 'tenant-aws-e2e',
          tenant_name: 'qa-org',
        },
      ],
      user: {
        email: 'workspaceagent@aortem.io',
      },
    }),
  )
}

const awsIntegration = (configured = false) => ({
  provider: 'aws',
  status: 'connected',
  account_identifier: '123456789012',
  config: {
    aws_account_id: '123456789012',
    role_arn: 'arn:aws:iam::123456789012:role/dcf-gke-role',
    region: 'us-east-1',
    bucket_name: configured ? bucketName : '',
    codebuild_project: configured ? codebuildProject : '',
    ecr_repository_uri: configured ? ecrRepositoryUri : '',
    lambda_execution_role_arn: configured ? lambdaExecutionRoleArn : '',
  },
})

const card = (provider) => cy.get(`[data-testid="provider-card-${provider}"]`)

describe('AWS OIDC integration', () => {
  let awsConnected
  let storageConfigured
  let deploymentStarted

  beforeEach(() => {
    awsConnected = false
    storageConfigured = false
    deploymentStarted = false

    cy.intercept('GET', '**/api/v1/me/tenant', {
      statusCode: 200,
      body: {
        id: 'tenant-aws-e2e',
        name: 'qa-org',
      },
    }).as('tenant')

    cy.intercept('GET', '**/api/v1/projects-list/qa-org', {
      statusCode: 200,
      body: {
        data: [project],
      },
    }).as('projects')

    cy.intercept('GET', `**/api/v1/functions/${projectId}`, {
      statusCode: 200,
      body: {
        success: true,
        data: [functionRecord],
      },
    }).as('functions')

    cy.intercept('GET', `**/api/v1/projects/${projectId}/integrations`, (req) => {
      req.reply({
        statusCode: 200,
        body: {
          success: true,
          integrations: awsConnected ? [awsIntegration(storageConfigured)] : [],
        },
      })
    }).as('integrations')

    cy.intercept('GET', `**/api/v1/projects/${projectId}/integrations/aws/oidc/setup-commands`, {
      statusCode: 200,
      body: {
        success: true,
        setupCommands: {
          warnings: ['Confirm the token audience is sts.amazonaws.com.'],
          steps: [
            {
              step: 1,
              title: 'Confirm your AWS identity',
              description: 'Verify you are logged in as an IAM admin.',
              commands: ['aws sts get-caller-identity'],
            },
            {
              step: 2,
              title: 'Create the role',
              description: 'Create the IAM role trusted by DCF.',
              commands: ['aws iam create-role --role-name dcf-gke-role'],
            },
          ],
          finalStep: {
            title: 'Prepare your Role ARN for verification',
            description: 'Continue to verification to paste your IAM Role ARN.',
            roleArnFormat: 'arn:aws:iam::<ACCOUNT_ID>:role/dcf-gke-role',
          },
        },
      },
    }).as('setupCommands')

    cy.intercept('POST', `**/api/v1/projects/${projectId}/integrations/aws/oidc/verify`, (req) => {
      expect(req.body).to.deep.equal({
        roleArn: 'arn:aws:iam::123456789012:role/dcf-gke-role',
        region: 'us-east-1',
      })
      awsConnected = true
      req.reply({
        statusCode: 200,
        body: {
          success: true,
          message: 'AWS OIDC trust verified successfully',
          accountId: '123456789012',
          roleArn: 'arn:aws:iam::123456789012:role/dcf-gke-role',
        },
      })
    }).as('verifyAws')

    cy.intercept('GET', `**/api/v1/projects/${projectId}/integrations/aws/bucket/config`, (req) => {
      req.reply({
        statusCode: 200,
        body: {
          success: true,
          configured: storageConfigured,
          bucketName: storageConfigured ? bucketName : '',
          codebuildProject: storageConfigured ? codebuildProject : '',
          ecrRepositoryUri: storageConfigured ? ecrRepositoryUri : '',
          lambdaExecutionRoleArn: storageConfigured ? lambdaExecutionRoleArn : '',
        },
      })
    }).as('bucketConfig')

    cy.intercept('GET', `**/api/v1/projects/${projectId}/integrations/aws/config`, (req) => {
      req.reply({
        statusCode: 200,
        body: {
          success: true,
          configured: true,
          bucketName,
          region: 'us-east-1',
          roleArn: 'arn:aws:iam::123456789012:role/dcf-gke-role',
          codebuildProject,
          ecrRepositoryUri,
          lambdaExecutionRoleArn,
        },
      })
    }).as('awsDeploymentConfig')

    cy.intercept('POST', `**/api/v1/projects/${projectId}/integrations/aws/bucket/validate`, (req) => {
      expect(req.body).to.deep.equal({
        bucketName,
        codebuildProject,
        ecrRepositoryUri,
        lambdaExecutionRoleArn,
      })
      req.reply({
        statusCode: 200,
        body: {
          success: true,
          provider: 'aws',
          bucketName,
          configured: true,
          codebuildProject,
          ecrRepositoryUri,
          lambdaExecutionRoleArn,
          check: {
            exists: true,
            accessible: true,
          },
        },
      })
    }).as('validateBucket')

    cy.intercept('POST', `**/api/v1/projects/${projectId}/integrations/aws/bucket/save`, (req) => {
      expect(req.body).to.deep.equal({
        bucketName,
        codebuildProject,
        ecrRepositoryUri,
        lambdaExecutionRoleArn,
      })
      storageConfigured = true
      req.reply({
        statusCode: 200,
        body: {
          success: true,
          message: 'Bucket configuration saved',
          integration: awsIntegration(true),
        },
      })
    }).as('saveBucket')

    cy.intercept('POST', `**/api/v1/projects/${projectId}/deployments`, (req) => {
      expect(req.body.provider).to.equal('aws')
      expect(req.body.functionId).to.equal(functionRecord.id)
      expect(req.body.target).to.deep.equal({
        region: 'us-east-1',
        bucketName,
        roleArn: 'arn:aws:iam::123456789012:role/dcf-gke-role',
        codebuildProject,
        ecrRepositoryUri,
        lambdaExecutionRoleArn,
      })
      expect(req.body.target).not.to.have.property('runtimeTarget')
      deploymentStarted = true
      req.reply({
        statusCode: 200,
        body: {
          success: true,
          deploymentId: 'dep-aws-smoke',
        },
      })
    }).as('startAwsDeployment')

    cy.intercept('GET', `**/api/v1/projects/${projectId}/deployments/dep-aws-smoke`, (req) => {
      req.reply({
        statusCode: 200,
        body: {
          success: true,
          deployment: {
            id: 'dep-aws-smoke',
            status: deploymentStarted ? 'queued' : 'pending',
          },
        },
      })
    }).as('deploymentStatus')

    cy.intercept('GET', `**/api/v1/projects/${projectId}/deployments/dep-aws-smoke/events?limit=100`, {
      statusCode: 200,
      body: {
        success: true,
        events: [
          {
            id: 'evt-aws-smoke',
            message: 'Submitting AWS deployment.',
          },
        ],
      },
    }).as('deploymentEvents')

    cy.intercept('GET', `**/api/v1/projects/${projectId}/deployments/${functionRecord.latest_deployment_id}`, {
      statusCode: 200,
      body: {
        success: true,
        deployment: {
          id: functionRecord.latest_deployment_id,
          status: 'succeeded',
        },
      },
    }).as('existingDeploymentStatus')
  })

  it('connects AWS with OIDC, configures S3 storage, and persists after refresh', () => {
    cy.visit('/enterprise', {
      onBeforeLoad: seedEnterpriseSession,
    })

    cy.get('[data-testid="sidebar-integrations"]').click()
    cy.get('[data-testid="project-select"]').select(projectId)
    cy.get('[data-testid="project-continue"]').click()

    card('aws').within(() => {
      cy.contains('AWS').should('be.visible')
      cy.contains('Not Connected').should('be.visible')
      cy.get('[data-testid="provider-connect-aws"]').click()
    })

    cy.contains('AWS OIDC Integration').should('be.visible')
    cy.contains('button', 'Fetch CLI Commands').click()
    cy.wait('@setupCommands')
    cy.contains('Confirm the token audience is sts.amazonaws.com.').should('be.visible')
    cy.contains('aws iam create-role --role-name dcf-gke-role').should('be.visible')

    cy.contains('button', 'Continue to Verification').click()
    cy.get('[data-testid="aws-role-arn"]').type('arn:aws:iam::123456789012:role/dcf-gke-role')
    cy.get('[data-testid="aws-region"]').type('us-east-1')
    cy.contains('button', 'Verify Connection').click()
    cy.wait('@verifyAws')
    cy.contains('AWS integration is connected').should('be.visible')

    cy.contains('button', 'Back to Integrations').click()
    card('aws').within(() => {
      cy.contains('Connected').should('be.visible')
      cy.get('[data-testid="provider-configure-storage-aws"]').click()
    })

    cy.contains('Configure Storage').should('be.visible')
    cy.get('[data-testid="storage-bucket-name"]').clear()
    cy.get('[data-testid="storage-bucket-name"]').type(bucketName)
    cy.get('[data-testid="aws-codebuild-project"]').clear()
    cy.get('[data-testid="aws-codebuild-project"]').type(codebuildProject)
    cy.get('[data-testid="aws-ecr-repository-uri"]').clear()
    cy.get('[data-testid="aws-ecr-repository-uri"]').type(ecrRepositoryUri)
    cy.get('[data-testid="aws-lambda-execution-role-arn"]').clear()
    cy.get('[data-testid="aws-lambda-execution-role-arn"]').type(lambdaExecutionRoleArn)
    cy.get('[data-testid="storage-validate"]').click()
    cy.wait('@validateBucket')
    cy.contains('Storage is accessible').should('be.visible')
    cy.get('[data-testid="storage-save"]').click()
    cy.wait('@saveBucket')

    card('aws').within(() => {
      cy.contains('Storage Configured').should('be.visible')
      cy.contains(`Bucket: ${bucketName}`).should('be.visible')
      cy.contains('Disconnect').should('be.visible')
    })

    cy.reload()
    cy.get('[data-testid="sidebar-integrations"]').click()
    cy.get('[data-testid="project-select"]').select(projectId)
    cy.get('[data-testid="project-continue"]').click()

    card('aws').within(() => {
      cy.contains('Connected').should('be.visible')
      cy.contains('Storage Configured').should('be.visible')
      cy.contains(`Bucket: ${bucketName}`).should('be.visible')
    })
  })

  it('starts AWS redeploys with AWS deployment config instead of a GCP target', () => {
    awsConnected = true
    storageConfigured = true

    cy.visit('/enterprise', {
      onBeforeLoad: seedEnterpriseSession,
    })

    cy.get('[data-testid="sidebar-functions"]').click()
    cy.wait('@functions')
    cy.contains(functionRecord.name).should('be.visible')

    cy.contains(functionRecord.name)
      .closest('.grid')
      .within(() => {
        cy.get('button').click()
      })

    cy.contains('button', 'Redeploy function').click()
    cy.wait('@awsDeploymentConfig')
    cy.wait('@startAwsDeployment')
    cy.contains('queued').should('be.visible')
  })
})
