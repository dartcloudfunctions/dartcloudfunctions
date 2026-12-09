type SuggestedFix = {
  title?: string
  description?: string
  command?: string
  role?: string
  member?: string
  subject?: string
}

type ErrorPayload = {
  error?: string
  message?: string
  errorCode?: string
  suggestedFix?: SuggestedFix
}

type ResolveFixStateOptions = {
  apiBaseUrl: string
  serviceAccountEmail: string
  projectNumber: string
  pool: string
  errorPayload?: ErrorPayload | null
}

type BuildSetupStateOptions = {
  apiBaseUrl: string
  gcpProjectId: string
  serviceAccountEmail: string
  projectNumber: string
  pool: string
  provider: string
}

const GCP_RUNTIME_ISSUER =
  'https://container.googleapis.com/v1/projects/aortem-prod/locations/us-central1/clusters/aortem-infrastructure-core-new'
export const DEFAULT_GCP_WORKLOAD_IDENTITY_POOL = 'dcf-gke-pool'
export const DEFAULT_GCP_WORKLOAD_IDENTITY_PROVIDER = 'dcf-gke-provider'

export const resolveGcpRuntimeSubject = (apiBaseUrl: string) => {
  const hostname = new URL(apiBaseUrl).hostname
  return hostname.startsWith('dev-')
    ? 'system:serviceaccount:dartcloudfunctions-dev:flux-system-dartcloudfunctions-dev'
    : 'system:serviceaccount:dartcloudfunctions-prod:flux-system-dartcloudfunctions-prod'
}

export const resolveGcpRuntimeIssuer = (_apiBaseUrl: string) => {
  return GCP_RUNTIME_ISSUER
}

export const resolveGcpRuntimeEnvironmentLabel = (apiBaseUrl: string) => {
  const hostname = new URL(apiBaseUrl).hostname
  return hostname.startsWith('dev-') ? 'Development' : 'Production'
}

export const buildGcpWorkloadIdentityPrincipal = (
  projectNumber: string,
  pool: string,
  subject: string,
) => {
  const resolvedProjectNumber = projectNumber.trim() || '<WORKLOAD_IDENTITY_PROJECT_NUMBER>'
  const resolvedPool = pool.trim() || '<WORKLOAD_IDENTITY_POOL>'
  const resolvedSubject = subject.trim() || '<WORKLOAD_IDENTITY_SUBJECT>'

  return `principal://iam.googleapis.com/projects/${resolvedProjectNumber}/locations/global/workloadIdentityPools/${resolvedPool}/subject/${resolvedSubject}`
}

export const buildDefaultGcpWifFix = ({
  apiBaseUrl,
  serviceAccountEmail,
  projectNumber,
  pool,
}: Omit<ResolveFixStateOptions, 'errorPayload'>) => {
  const subject = resolveGcpRuntimeSubject(apiBaseUrl)
  const member = buildGcpWorkloadIdentityPrincipal(projectNumber, pool, subject)
  const resolvedServiceAccount = serviceAccountEmail.trim() || '<SERVICE_ACCOUNT_EMAIL>'

  return {
    title: 'Required GCP Setup',
    description:
      'Run this command in your GCP project before verifying the connection. ' +
      'It grants the configured workload identity principal permission to impersonate your service account.',
    command: [
      'gcloud iam service-accounts add-iam-policy-binding \\',
      `  ${resolvedServiceAccount} \\`,
      '  --role="roles/iam.workloadIdentityUser" \\',
      `  --member="${member}"`,
    ].join('\n'),
    footer: 'Replace with your service account email if needed.',
    tone: 'warning',
    role: 'roles/iam.workloadIdentityUser',
    member,
    subject,
  }
}

export const resolveGcpWifFixState = ({
  apiBaseUrl,
  serviceAccountEmail,
  projectNumber,
  pool,
  errorPayload,
}: ResolveFixStateOptions) => {
  const fallback = buildDefaultGcpWifFix({
    apiBaseUrl,
    serviceAccountEmail,
    projectNumber,
    pool,
  })

  if (!errorPayload?.errorCode) {
    return fallback
  }

  const suggestedFix = errorPayload.suggestedFix || {}
  const errorCode = errorPayload.errorCode.trim()
  const isBindingError = errorCode === 'WORKLOAD_IDENTITY_BINDING_MISSING'

  return {
    title:
      suggestedFix.title ||
      (isBindingError
        ? 'Service Account Impersonation Permission Missing'
        : 'GCP Verification Error'),
    description:
      suggestedFix.description ||
      (isBindingError
        ? 'DCF cannot impersonate your service account. Grant the configured workload identity principal the Workload Identity User role, then verify again.'
        : fallback.description),
    command: suggestedFix.command?.trim() || fallback.command,
    footer: isBindingError
      ? 'Run this command, wait a few seconds, then click Verify Connection again.'
      : fallback.footer,
    tone: isBindingError ? 'error' : 'warning',
    role: suggestedFix.role?.trim() || fallback.role,
    member: suggestedFix.member?.trim() || fallback.member,
    subject: suggestedFix.subject?.trim() || fallback.subject,
    errorCode,
  }
}

export const buildGcpCustomerSetupState = ({
  apiBaseUrl,
  gcpProjectId,
  serviceAccountEmail,
  projectNumber,
  pool,
  provider,
}: BuildSetupStateOptions) => {
  const environmentLabel = resolveGcpRuntimeEnvironmentLabel(apiBaseUrl)
  const issuer = resolveGcpRuntimeIssuer(apiBaseUrl)
  const subject = resolveGcpRuntimeSubject(apiBaseUrl)
  const resolvedProjectId = gcpProjectId.trim() || '<GCP_PROJECT_ID>'
  const resolvedServiceAccount = serviceAccountEmail.trim() || '<SERVICE_ACCOUNT_EMAIL>'
  const resolvedProjectNumber = projectNumber.trim() || '<WORKLOAD_IDENTITY_PROJECT_NUMBER>'
  const resolvedPool = pool.trim() || DEFAULT_GCP_WORKLOAD_IDENTITY_POOL
  const resolvedProvider = provider.trim() || DEFAULT_GCP_WORKLOAD_IDENTITY_PROVIDER
  const member = buildGcpWorkloadIdentityPrincipal(resolvedProjectNumber, resolvedPool, subject)
  //
  return {
    environmentLabel,
    issuer,
    subject,
    member,
    setupCommand: [
      `PROJECT_ID="${resolvedProjectId}"`,
      `IDENTITY_HOST_PROJECT="${resolvedProjectNumber}"`,
      `CUSTOMER_SA="${resolvedServiceAccount}"`,
      `POOL_ID="${resolvedPool}"`,
      `PROVIDER_ID="${resolvedProvider}"`,
      '',
      `DCF_ISSUER="${issuer}"`,
      `DCF_SUBJECT="${subject}"`,
      '',
      'gcloud iam workload-identity-pools create "$POOL_ID" \\',
      '  --project="$IDENTITY_HOST_PROJECT" \\',
      '  --location="global" \\',
      '  --display-name="DCF GKE Pool"',
      '',
      'gcloud iam workload-identity-pools providers create-oidc "$PROVIDER_ID" \\',
      '  --project="$IDENTITY_HOST_PROJECT" \\',
      '  --location="global" \\',
      '  --workload-identity-pool="$POOL_ID" \\',
      '  --display-name="DCF Provider" \\',
      '  --issuer-uri="$DCF_ISSUER" \\',
      '  --allowed-audiences="$DCF_ISSUER" \\',
      '  --attribute-mapping="google.subject=assertion.sub"',
      '',
      'gcloud iam service-accounts add-iam-policy-binding \\',
      '  "$CUSTOMER_SA" \\',
      '  --role="roles/iam.workloadIdentityUser" \\',
      `  --member="${member}"`,
      '',

      '# ================================',
      '# Grant deployment permissions (REQUIRED)',
      '# ================================',

      '# Allow DCF to impersonate customers service account',
      'gcloud iam service-accounts add-iam-policy-binding "$CUSTOMER_SA" \\',
      '  --member="serviceAccount:flux-gsa-dartcloudfunctions@aortem-prod.iam.gserviceaccount.com" \\',
      '  --role="roles/iam.serviceAccountTokenCreator"',
      '',

      '# Cloud Run deploy (least privilege)',
      'gcloud projects add-iam-policy-binding "$PROJECT_ID" \\',
      '  --member="serviceAccount:$CUSTOMER_SA" \\',
      '  --role="roles/run.developer"',
      '',

      '# Allow acting as runtime service account',
      'gcloud projects add-iam-policy-binding "$PROJECT_ID" \\',
      '  --member="serviceAccount:$CUSTOMER_SA" \\',
      '  --role="roles/iam.serviceAccountUser"',
      '',

      '# Cloud Build (build container)',
      'gcloud projects add-iam-policy-binding "$PROJECT_ID" \\',
      '  --member="serviceAccount:$CUSTOMER_SA" \\',
      '  --role="roles/cloudbuild.builds.builder"',
      '',

      '# Storage access (GCS bucket)',
      'gcloud projects add-iam-policy-binding "$PROJECT_ID" \\',
      '  --member="serviceAccount:$CUSTOMER_SA" \\',
      '  --role="roles/storage.objectAdmin"',
      '',

      '# View logs (important for UI + debugging)',
      'gcloud projects add-iam-policy-binding "$PROJECT_ID" \\',
      '  --member="serviceAccount:$CUSTOMER_SA" \\',
      '  --role="roles/viewer"',
      '',

      '# Token creation (auth / edge cases)',
      'gcloud projects add-iam-policy-binding "$PROJECT_ID" \\',
      '  --member="serviceAccount:$CUSTOMER_SA" \\',
      '  --role="roles/iam.serviceAccountTokenCreator"',
    ].join('\n'),
  }
}
