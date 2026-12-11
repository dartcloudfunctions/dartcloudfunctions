## Choose a backend build

For the public backend, run `dart pub get` in this directory and compile `api/bin/server.dart`. Dependencies resolve from pub.dev. Local development uses the local runner. The public build serves pricing and the project API. Stripe checkout, Stripe webhooks and metered Suite operations require the [optional hosted integrations](../integrations/hosted/README.md). Without them those routes return HTTP 503. A public deployment can use its own Google Cloud configuration for Secret Manager.

# DartCloudFunctions Backend Deployment Runbook

This document is the source of truth for the current deployment orchestration flow across frontend, backend runner, and GCP-hosted runtime.

## Scope

This README covers:

- Frontend deployment UX/API flow.
- Backend async deployment queue + event timeline.
- Artifact handling (GCS/HTTP/local + fallback zip build).
- AWS/Azure dynamic auth model.
- GCP image build + Artifact Registry + GKE rollout for this backend service.

This README does not assume production is live yet. API contract can still evolve, but this reflects what is currently implemented.

## Admin Control Plane (Current)

The product is split across Firebase Hosting frontends and GKE-hosted APIs.

Production host model:

- Admin frontend: `https://manage-ops.dartcloudfunctions.com`
- Public frontend: `https://app.dartcloudfunctions.com`
- Admin API: `https://admin.dartcloudfunctions.com`
- Public API: `https://api.dartcloudfunctions.com`

Development host model:

- Admin API: `https://dev-admin.dartcloudfunctions.com`
- Public API: `https://dev-api.dartcloudfunctions.com`
- Frontend branches are normally served from Firebase Hosting preview channels, so there is no single stable dev frontend origin.
- Preview frontend URLs must continue to call the shared dev API hosts above.
- Dev backend runtime must not depend on Firebase preview-channel asset URLs.
- Shared public Azure ARM base templates are served from `https://app.dartcloudfunctions.com/azure/*` for both environments.

Firebase Hosting sites:

- Admin frontend site target: `dartcloudfunctions-admin`
- Public frontend site target: `dartcloudfunctions-prod`

Operational rules:

- The admin frontend uses Firebase Authentication / Identity Platform for SSO.
- The backend remains the source of truth for admin eligibility by verifying the Firebase ID token server-side.
- Admin auth bootstrap happens through `POST /auth/sso` on the admin API host.
- Protected admin routes live under `/api/v1/admin/*` on the admin API host.
- `@aortem.io` users are auto-provisioned as `viewer`.
- `viewer` is read-only.
- Elevated access must be granted explicitly.
- `jandrews@aortem.io` is in the default bootstrap `super_user` allowlist. Set `ADMIN_SUPER_USER_EMAILS` to the full approved list for each environment.

Routing rules:

- The active backend HTTP entrypoint is `backend/api/bin/server.dart`.
- That runtime serves both the public API and the admin control-plane API from the same backend process.
- Router composition lives in `backend/api/lib/route/route.dart`:
  - `AdminApiRoutes` owns `/auth/*` and `/api/v1/admin/*`
  - `UserApiRoutes` owns the public `/api/v1/*` product surface
- Host-based dispatch happens in `backend/api/bin/server.dart` using `ADMIN_API_HOSTS` plus a localhost path fallback for local development.
- The backend now routes admin traffic by an explicit admin API host allowlist instead of checking whether the host contains `admin.`.
- There is no hardcoded default admin host in code anymore.
- `ADMIN_API_HOSTS` is required in every backend environment and must list the admin API hostnames for that runtime.
- Dev backend example: `ADMIN_API_HOSTS=dev-admin.dartcloudfunctions.com`
- Prod backend example: `ADMIN_API_HOSTS=admin.dartcloudfunctions.com`
- Local development still routes `/auth/*` and `/api/v1/admin/*` to the admin router on `localhost` and `127.0.0.1`.

Frontend configuration:

- GitLab `BACKEND_ADMIN_API_BASE_URL_DEV` should point to `https://dev-admin.dartcloudfunctions.com`
- GitLab `BACKEND_ADMIN_API_BASE_URL_PROD` should point to `https://admin.dartcloudfunctions.com`
- GitLab `BACKEND_PUBLIC_API_BASE_URL_DEV` should point to `https://dev-api.dartcloudfunctions.com`
- GitLab `BACKEND_PUBLIC_API_BASE_URL_PROD` should point to `https://api.dartcloudfunctions.com`
- These values are consumed by Firebase/Nuxt builds as `NUXT_PUBLIC_API_BASE_URL`
- These GitLab variables are frontend/admin build inputs only; they do not replace backend runtime host-routing config.
- Preview frontend builds should still point to the shared dev APIs; they do not get branch-specific backend URLs
- `NUXT_PUBLIC_ADMIN_IDENTITY_PROVIDER_TYPE` defaults to `oidc`
- `NUXT_PUBLIC_ADMIN_IDENTITY_PROVIDER_ID` defaults to `dartcloudfunctions-admin`

Backend runtime configuration:

- `ADMIN_API_HOSTS` is required and must match the admin API hostname for that environment.
- In Kubernetes deployments, `ADMIN_API_HOSTS` should come from the deployment manifest or Helm values for that environment, not from the Firebase Hosting GitLab variables.
- `ADMIN_API_BASE_URL` is required and should match the admin API URL.
- `PUBLIC_API_BASE_URL` or `DCF_PUBLIC_API_BASE_URL` is required and should match the public API URL.
- `PUBLIC_APP_BASE_URL` is optional for general runtime startup, but required for backend-generated public app links such as invite emails.
- `ADMIN_APP_BASE_URL` is optional for general runtime startup, but required for backend-generated admin invitation links and for including the admin frontend origin explicitly in backend CORS/config.
- `OPS_APP_BASE_URL` is optional and should only be set if you still serve an additional ops/admin frontend origin.
- `WORKLOAD_IDENTITY_SERVICE_ACCOUNT_EMAIL` is required and must be the GCP service account email the backend should use for Firebase Admin / Identity Toolkit server-credential calls.
- Production runtime values:
  - `ADMIN_API_HOSTS=admin.dartcloudfunctions.com`
  - `ADMIN_API_BASE_URL=https://admin.dartcloudfunctions.com`
  - `PUBLIC_API_BASE_URL=https://api.dartcloudfunctions.com`
  - `ADMIN_APP_BASE_URL=https://manage-ops.dartcloudfunctions.com`
  - `PUBLIC_APP_BASE_URL=https://app.dartcloudfunctions.com`
  - `WORKLOAD_IDENTITY_SERVICE_ACCOUNT_EMAIL=flux-gsa-dartcloudfunctions@aortem-prod.iam.gserviceaccount.com`
- Development runtime values:
  - `ADMIN_API_HOSTS=dev-admin.dartcloudfunctions.com`
  - `ADMIN_API_BASE_URL=https://dev-admin.dartcloudfunctions.com`
  - `PUBLIC_API_BASE_URL=https://dev-api.dartcloudfunctions.com`
  - `WORKLOAD_IDENTITY_SERVICE_ACCOUNT_EMAIL=flux-gsa-dcf-dev@aortem-prod.iam.gserviceaccount.com`
  - `GKE_SERVICE_ACCOUNT_SUBJECT=system:serviceaccount:dartcloudfunctions-dev:flux-system-dartcloudfunctions-dev`
  - do not assume a single stable dev frontend origin when using Firebase preview channels
  - allow preview frontend origins through `CORS_ALLOWED_ORIGINS`

Where configuration lives:

- Frontend API base URLs live in GitLab CI variables because they are baked into Firebase/Nuxt builds.
- Backend runtime host/base-url values live in the GKE HelmRelease configuration in the separate `devops` repo.
- Do not add new backend runtime host variables to GitLab just to configure the running GKE service.

Preview-channel rules:

- Non-`main` frontend/admin branches deploy to Firebase Hosting preview channels.
- Feature-branch previews may call branch preview APIs for normal app traffic.
- Real cloud deployment lifecycle calls must use the stable dev/prod backend
  through `NUXT_PUBLIC_DEPLOYMENT_API_BASE_URL`, because preview backends keep
  `DCF_DEPLOYMENT_SUBMISSIONS_ENABLED=false`.
- Stable dev APIs:
  - `https://dev-admin.dartcloudfunctions.com`
  - `https://dev-api.dartcloudfunctions.com`
- Because preview URLs change per branch/channel, backend CORS for dev must allow preview origins with wildcard patterns in `CORS_ALLOWED_ORIGINS`.
- Preview URLs are not canonical backend app-base URLs.

APIDog files:

- Main product API spec: `backend/internal-tooling/apidog/dartcloudfunctions.openapi.yaml`
- Dedicated admin API spec: `backend/internal-tooling/apidog/dcf-admin-api.openapi.yaml`

Admin feature flag operations:

- DCF-owned runtime flags are controlled from the admin dashboard under Feature Flags.
- The admin API proxies these operations to IntelliToggle through the public OAuth2/API surface; it does not write IntelliToggle data directly.
- Read-only admin viewers can inspect current flag configuration and evaluate a flag.
- Write operations require `admin` or `super_user`.
- The backend only allows the DCF-owned flag catalog to be managed from this surface:
  - `limits.global.max_projects`
  - `limits.project.max_functions`
  - `limits.project.max_default_functions`
  - `features.compute.can_deploy`
- Admin endpoints:
  - `GET /api/v1/admin/feature-flags`
  - `POST /api/v1/admin/feature-flags/bootstrap`
  - `GET /api/v1/admin/feature-flags/{flagKey}`
  - `PATCH /api/v1/admin/feature-flags/{flagKey}`
  - `POST /api/v1/admin/feature-flags/{flagKey}/evaluate`
- Each endpoint accepts optional `environment=development|production` to target the matching IntelliToggle environment.

Admin dashboard invitations:

- The admin frontend uses the admin API facade for dashboard access invites:
  - `GET /api/v1/admin/invitations`
  - `POST /api/v1/admin/invitations`
  - `POST /api/v1/admin/invitations/resend`
  - `DELETE /api/v1/admin/invitations`
- These endpoints write to the canonical `user_profiles.public.user_invitations` table with the admin invitation scope; they do not restore the removed `admin_invitations` table.
- Creating or resending an admin invitation requires backend `ADMIN_APP_BASE_URL` so the email links to the admin login flow.

Admin app-user operations:

- `GET /api/v1/admin/users/{id}` reads from the app-user `users` table.
- `PATCH /api/v1/admin/users/{id}/status` updates app-user active status.
- `PATCH /api/v1/admin/users/{id}/role` updates app-user role for internal operator workflows.

Database note:

- Admin role support now includes `viewer`
- Apply `backend/internal-tooling/sql/migrations/2026-04-02_application_data_expand_admin_roles_for_viewer_access.sql` in environments that need the updated `admin_users` role constraint

## User/Invitation Data Model (Current)

The invitation system is single-path and tenant-scoped, with membership now
modeled separately from the canonical user row.

- Canonical invite endpoints are under `/api/v1/invite*` and `/api/v1/invites/pending`.
- Canonical active-member removal endpoint is `DELETE /api/v1/users/{uid}`.
- Canonical invite table is `public.user_invitations`.
- Canonical tenant-membership table is `public.tenant_users` in `user_profiles`.
- Invite roles are `admin | editor | viewer`.
- `public.admin_invitations` is removed in clean-start environments.
- Legacy admin-invitation route/service flow is removed from runtime code.
- Invitation email delivery is backend-owned and Brevo-only. Firebase remains
  the identity/token provider, but Firebase email-link delivery is not used for
  workspace or admin invitations.
- Invite links require the correct frontend base URL: `PUBLIC_APP_BASE_URL` for
  public workspace invites and `ADMIN_APP_BASE_URL` for admin dashboard
  invites. Do not use production fallbacks or guessed Firebase Hosting preview
  URLs.

Member removal rules:

- Only `owner` and `admin` users can remove active members.
- Removed members are removed from the active tenant membership. Users are only
  deactivated when they no longer belong to any tenant.
- Owners cannot remove themselves through the organization-removal endpoint.
- The final remaining `owner` in a tenant cannot be removed.

Member role-update rules:

- `PUT /api/v1/users/{uid}/role` is tenant-scoped and must only target a user in the requester's current tenant.
- Only `owner` users can grant `owner` or change an existing `owner` role.
- The final remaining `owner` in a tenant cannot be demoted through the role-update endpoint.

Auth bootstrap contract:

- Auth endpoints return both canonical user role and active tenant role explicitly.
- `user.role` is the canonical/default role stored on the `users` row.
- `active_tenant_role` is the tenant-scoped role for the currently active tenant context and is the field frontend authorization checks should use.
- `canonical_role` mirrors the canonical/default role reflected on the `users` row and in Firebase custom claims.
- `active_tenant_id` identifies the tenant selected for the current auth response.
- `canonical_tenant_id` identifies the canonical/default tenant linked on the `users` row.
- `tenants` contains all tenant memberships available to the user.
- Frontends must not assume `user.role` equals the active tenant role for multi-tenant users.
- Frontend session storage should persist `active_tenant_id`, `active_tenant_role`, `canonical_tenant_id`, `canonical_role`, and `tenants` from the auth response.
- Public auth bootstrap endpoints (`/api/v1/auth/signup`, `/api/v1/auth/login`, and `/api/v1/auth/signin/*`) verify the submitted Firebase ID token and use the token email claim as the bootstrap email. They must not depend on Firebase Admin SDK or Identity Toolkit user lookup permissions to create or link the tenant/user record.
- Only protected product endpoints should run `authenticateFirebaseToken`; `/api/v1/auth/logout` is the protected auth endpoint.

Database split:

- `user_profiles`: auth/user/invitation tables (`users`, `user_invitations`, related profile/security data).
- `application_data`: product/domain tables (projects, functions, tenants, etc.), no invitation tables.

Tenant identity rules:

- `tenants` is the canonical workspace model in `application_data`.
- `tenant_users` is the authoritative membership source in `user_profiles`.
- `users.tenant_id` is the compatibility/default active tenant link used as the
  canonical tenant for legacy flows and custom claims.
- `users.organization_id` is a compatibility alias for the same tenant/workspace identifier.
- `users.organization_id` must not have a foreign key to `public.organizations(id)`.
- New-user bootstrap writes tenant identifiers, not rows in a separate organizations table.
- Authenticated callers may send `X-Tenant-ID` to select which tenant context
  to use when they belong to multiple tenants.

Project API rules:

- Protected project endpoints derive identity from the Firebase ID token in `Authorization: Bearer <idToken>`.
- `POST /api/v1/create-projects` is tenant-scoped. Client-supplied `uid` values are ignored.
- Project limits are enforced against the authenticated `tenant_id`, not the caller-provided `organization_name`.
- `organization_name` remains a project metadata/display field for compatibility with the current frontend.
- Current plan policy:
  - Sandbox keeps its existing trial restrictions and has no deployable cloud provider access.
  - Standard, Enhanced, and Enterprise resolve `limits.global.max_projects` to unlimited.
  - Standard, Enhanced, and Enterprise resolve `limits.project.max_functions` to unlimited.
  - Standard remains restricted to GCP-only provider access.
  - Enhanced and Enterprise can use GCP, AWS, and Azure.
  - Provider-specific integration, storage upload, bucket, and deployment APIs return `403 PROVIDER_NOT_ALLOWED_FOR_PLAN` when the requested provider is outside the active plan.

Backend connection routing:

- `getUserConnection()` -> `user_profiles`
- `getAppConnection()` -> `application_data`

Cloud SQL connectivity:

- The backend now connects to Cloud SQL through the proxy sidecar only.
- Required runtime config: `DB_PROXY_HOST`, `DB_PROXY_PORT`, `DB_USERNAME`, `WORKLOAD_IDENTITY_SERVICE_ACCOUNT_EMAIL`.
- Optional pool tuning config: `DB_POOL_MAX_CONNECTIONS`, `DB_POOL_IDLE_TIMEOUT_SECONDS`, `DB_POOL_MAX_LIFETIME_SECONDS`.
- `DB_POOL_MAX_CONNECTIONS` is per database pool and the backend uses separate pools for `application_data` and `user_profiles`.
- Defaults are intentionally conservative: dev/non-prod uses 1 connection per database, prod uses 3 per database, idle timeout is 60 seconds, and max lifetime is 10 minutes for dev/non-prod or 30 minutes for prod.
- The Dart app always connects to the proxy with client-side SSL disabled; TLS/IAM are handled by the proxy-to-Cloud-SQL leg.
- `DB_HOST`, `DB_PORT`, `DB_SSL_MODE`, `DB_AUTH_MODE`, and `DB_PASSWORD` are no longer part of the backend runtime contract.
- `WORKLOAD_IDENTITY_SERVICE_ACCOUNT_EMAIL` is not derived from `DB_USERNAME`; set it explicitly per environment.
- No SQL migration is required for this connectivity change.
- No APIDog/OpenAPI schema update is required for this connectivity change because no HTTP request or response contract changed.

## Device Headers

Authenticated browser clients may send optional device-context headers with API requests.

- `x-client-device-id`: stable client-generated device UUID used to correlate the browser/device
- `x-device-name`: human-readable device label such as `Chrome on macOS`
- `x-device-type`: form factor classification: `desktop | mobile | tablet`

These headers are not required for Firebase auth to succeed. When present, the backend uses them to update the connected-device/session record for the authenticated user.

## Avatar Contract

Avatar storage remains private and server-mediated.

- Canonical read path: `GET /api/v1/me/avatar`
- Canonical upload path: `POST /api/v1/me/avatar`
- Canonical delete path: `DELETE /api/v1/me/avatar`
- Upload contract: `multipart/form-data` with a single file field named `avatar`
- Read contract: authenticated binary image response streamed from GCS via the API
- Profile payloads may include `avatar_url`, but browser clients using bearer tokens should still fetch the avatar endpoint with `Authorization` and render the returned blob URL

Storage configuration:

- `AVATAR_BUCKET_NAME` selects the private GCS bucket used for avatar objects
- `AVATAR_BUCKET_NAME` is required in deployed environments; the backend no longer falls back to a shared default bucket
- Prefer resolving `AVATAR_BUCKET_NAME` from Secret Manager per GCP project rather than hardcoding it in Helm
- Current expected runtime values:
  - `prod`: `AVATAR_BUCKET_NAME=dartcloudfunctions-avatars`
  - `dev`: `AVATAR_BUCKET_NAME=dartcloudfunctions-dev-avatars`

Operational expectation:

- Keep the avatar bucket private
- Enforce UBLA and PAP at the bucket level outside this repo

## Azure WIF Auth Rule

Azure integration has two deliberate exceptions to the global Firebase auth rule.

- `POST /api/v1/projects/{projectId}/integrations/azure/wif/register` requires `Authorization: Bearer <Firebase ID token>`.
- `POST /api/v1/projects/{projectId}/integrations/azure/wif/verify` requires `Authorization: Bearer <Firebase ID token>`.
- `POST /api/v1/projects/{projectId}/integrations/azure/resources/template` requires `Authorization: Bearer <Firebase ID token>`.
- `GET /api/v1/projects/{projectId}/integrations/azure/wif/template/{token}` is public-by-token for Azure Portal template fetches and manual fallback/debugging.
- `GET /api/v1/projects/{projectId}/integrations/azure/resources/template/{token}` is public-by-token for Azure Portal template fetches during the second-step resource deployment flow.

These public template routes are still constrained by:

- project-scoped lookup
- per-request random token
- token expiry validation
- CORS allows `https://portal.azure.com` only for these tokenized template routes

Do not broaden this exception to `/integrations/azure/*`; only the tokenized template downloads should bypass bearer auth.

## AWS OIDC Frontend Runbook

Use this sequence for AWS onboarding and Lambda deployment readiness.

### 0) Ownership boundary

DCF owns:

- the API and frontend onboarding flow
- the Kubernetes projected service account token mounted for AWS web identity
- the `AWS_WEB_IDENTITY_TOKEN_FILE` or saved `oidc_token_path` used by the API and deployment runner
- STS verification through `AssumeRoleWithWebIdentity`
- S3 bucket validation and artifact upload/read/delete with OIDC temporary credentials
- deployment runner injection of `AWS_ROLE_ARN`, `AWS_WEB_IDENTITY_TOKEN_FILE`, and `AWS_REGION`
- CodeBuild start/status orchestration

The customer owns:

- the AWS account and target region
- the IAM OIDC provider that trusts the DCF issuer with audience `sts.amazonaws.com`
- the IAM role trust policy that matches the DCF issuer and subject exactly
- the IAM permissions policy for the DCF assumed role
- the S3 artifact bucket
- the ECR repository used for Lambda container images
- the CodeBuild project and CodeBuild service role
- the Lambda execution role used by the DCF-supplied buildspec to create or update Lambda resources
- an ECR repository policy that allows the Lambda service to pull the built image

Important boundary:

- DCF must not store static AWS access keys for this flow.
- DCF stores only customer resource references and verification metadata on `application_data.public.project_integrations.config`.
- The CodeBuild project is customer-owned today, but DCF supplies the standard buildspec on every build. For production readiness, keep every customer on the same supported project contract rather than allowing one-off CodeBuild behavior per account.

### 1) Internal platform prerequisites

Before AWS E2E can pass, the DCF runtime must have a projected Kubernetes
service account token with audience `sts.amazonaws.com`.

Required runtime values:

- `AWS_WEB_IDENTITY_TOKEN_FILE` or `AWS_OIDC_TOKEN_FILE`
  - path to the projected token file
- `GKE_OIDC_ISSUER`
  - issuer URL expected by AWS IAM OIDC provider setup
- `GKE_SERVICE_ACCOUNT_SUBJECT`, `GKE_KSA`, or the pod namespace/service account env used to derive the subject
  - must match the subject in the customer IAM role trust policy

The setup command endpoint attempts to read and decode the runtime token. If the token is missing or does not include `sts.amazonaws.com`, it returns a warning. Treat that warning as an internal platform blocker before real AWS E2E QA.

### 2) Customer-side prerequisites

Before DCF verification starts, the customer must already have or be ready to
create:

- IAM OIDC provider for the DCF issuer
- IAM role for DCF to assume with `sts:AssumeRoleWithWebIdentity`
- S3 artifact bucket
- ECR repository for Lambda container images
- CodeBuild project in the selected region
- CodeBuild service role that can read the staged artifact, push to ECR, and update Lambda
- Lambda execution role used by the DCF-supplied buildspec

### 3) Frontend call order

1. `GET /api/v1/projects/{projectId}/integrations/aws/oidc/setup-commands`
2. Customer runs the returned AWS CLI commands in their AWS account.
3. `POST /api/v1/projects/{projectId}/integrations/aws/oidc/verify`
4. `POST /api/v1/projects/{projectId}/integrations/aws/bucket/validate`
5. `POST /api/v1/projects/{projectId}/integrations/aws/bucket/save`
6. `GET /api/v1/projects/{projectId}/integrations/aws/bucket/config`

Important behavior:

- All protected AWS integration endpoints require `Authorization: Bearer <Firebase ID token>`.
- `verify` reads the runtime web identity token and calls AWS STS directly.
- Bucket validation uses the connected AWS OIDC role, not static S3 keys.
- Bucket save requires `bucketName`, `codebuildProject`, `ecrRepositoryUri`, and `lambdaExecutionRoleArn`.
- Preview environments should not attempt customer cloud deployment unless the preview namespace has a deliberately trusted subject. Stable dev/prod subjects are the supported trust targets.

### 4) Request contract

Verify request:

```json
{
  "roleArn": "arn:aws:iam::123456789012:role/dcf-gke-role",
  "region": "us-east-1"
}
```

Bucket save request:

```json
{
  "bucketName": "dcf-customer-artifacts",
  "codebuildProject": "dcf-lambda-build",
  "ecrRepositoryUri": "123456789012.dkr.ecr.us-east-1.amazonaws.com/dcf-lambda-repo",
  "lambdaExecutionRoleArn": "arn:aws:iam::123456789012:role/lambda-execution-role"
}
```

After validation, the backend stores the connected AWS integration fields:

- `auth_type = oidc_web_identity`
- `role_arn`
- `region`
- `oidc_issuer`
- `oidc_subject`
- `oidc_token_path`
- `oidc_token_audiences`
- `verified_at`
- `aws_account_id`
- `bucket_name`
- `codebuild_project`
- `ecr_repository_uri`
- `lambda_execution_role_arn`

### 5) Customer IAM policy requirements

The DCF assumed role needs:

- `s3:GetBucketLocation` on the artifact bucket
- `s3:ListBucket` on the artifact bucket
- `s3:GetObject`, `s3:PutObject`, and `s3:DeleteObject` on artifact objects
- `codebuild:StartBuild` and `codebuild:BatchGetBuilds` on the selected CodeBuild project
- `lambda:DeleteFunctionUrlConfig`, `lambda:RemovePermission`, and `lambda:DeleteFunction` when DCF undeploy is expected to remove Lambda resources directly
- `lambda:GetFunction` and `lambda:GetFunctionUrlConfig` when DCF should persist the deployed Function URL endpoint

The CodeBuild service role needs:

- read access to `s3://<bucket>/builds/app.zip`
- ECR authorization plus image push permissions on the target repository
- ECR repository policy access for `lambda.amazonaws.com` to call `ecr:BatchGetImage` and `ecr:GetDownloadUrlForLayer` on the target repository
- CloudWatch Logs write permissions
- the Lambda and IAM permissions required by the DCF-supplied buildspec, including `lambda:TagResource` when the buildspec creates tagged Lambda functions
- public Lambda Function URL permissions for both `lambda:InvokeFunctionUrl` and `lambda:InvokeFunction` constrained with `lambda:InvokedViaFunctionUrl`

### 6) Active deployer contract

The current AWS deployment script requires these environment variables:

- `AWS_ROLE_ARN`
- `AWS_WEB_IDENTITY_TOKEN_FILE`
- `AWS_REGION`

The current AWS deployment script requires these params:

- `region`
- `bucket`
- `codebuild_project`
- `ecr_repository_uri`
- `lambda_execution_role_arn`
- `function_name`

Deployment behavior:

- uploads the deployment zip to `s3://<bucket>/builds/app.zip`
- starts CodeBuild with the standard DCF buildspec override and `S3_BUCKET`, `S3_KEY=builds/app.zip`, `FUNCTION_NAME`, `AWS_REGION`, `ECR_REPOSITORY_URI`, and `LAMBDA_EXECUTION_ROLE_ARN`
- waits for CodeBuild to reach `SUCCEEDED`
- reports `DCF_RUNTIME_TARGET=lambda`, `DCF_FUNCTION_NAME`, `DCF_REGION`, `DCF_BUCKET`, `DCF_CODEBUILD_PROJECT`, `DCF_ECR_REPOSITORY_URI`, and `DCF_LAMBDA_EXECUTION_ROLE_ARN`
- reports `DCF_ENDPOINT` when the CodeBuild project created a Lambda Function URL and the DCF assumed role can read it

Standard CodeBuild template:

- source: `backend/functions/aws/codebuild/buildspec.lambda-container.yml`
- supplied by DCF as the `start-build` buildspec override so customers do not maintain divergent buildspecs
- builds the customer Dart HTTP server as a Lambda container image
- injects AWS Lambda Web Adapter when the submitted Dockerfile does not already include it
- accepts DCF-provided overrides for `S3_BUCKET`, `S3_KEY`, `FUNCTION_NAME`, `AWS_REGION`, `ECR_REPOSITORY_URI`, and `LAMBDA_EXECUTION_ROLE_ARN`

Undeploy behavior:

- uses the same AWS OIDC environment
- deletes Lambda function URL config when present
- removes public Lambda permission when present
- deletes the Lambda function

### 7) Real AWS E2E QA inputs

Internal AWS OIDC smoke tests should use the management-account-backed
`dcf-qa` AWS SSO profile unless a ticket explicitly calls for another account.
Do not use long-lived static AWS keys for this QA path.

The older QA account has a CodeBuild queued-build quota of 0. If CodeBuild
returns `AccountLimitExceededException: Cannot have more than 0 builds in queue for the account`,
switch the smoke resources to the management account or raise the QA account
quota.

Before a live test, verify the SSO session:

```powershell
aws sso login --profile dcf-qa
aws sts get-caller-identity --profile dcf-qa --output json
```

The current reusable QA resources are:

- AWS account ID: `621176505741`
- Region: `us-east-1`
- IAM OIDC provider:
  `arn:aws:iam::621176505741:oidc-provider/container.googleapis.com/v1/projects/aortem-prod/locations/us-central1/clusters/aortem-infrastructure-core-new`
- DCF OIDC role ARN: `arn:aws:iam::621176505741:role/dcf-gke-role-qa`
- S3 artifact bucket: `dcf-aws-oidc-qa-artifacts-621176505741`
- CodeBuild project: `dcf-lambda-build-qa`

The QA trust policy must stay restricted to:

- issuer:
  `https://container.googleapis.com/v1/projects/aortem-prod/locations/us-central1/clusters/aortem-infrastructure-core-new`
- subject:
  `system:serviceaccount:dartcloudfunctions-dev:flux-system-dartcloudfunctions-dev`
- audience: `sts.amazonaws.com`

The QA bucket must stay private and hardened:

- public access block enabled
- `BucketOwnerEnforced` object ownership
- AES256 default encryption
- bucket policy denying insecure transport

Live QA must prove the browser and backend path, not just AWS CLI access:

1. Use the Firefox QA profile and `/qa-login` as `workspaceagent@aortem.io`.
2. Open the dev or Firebase preview frontend.
3. Select a QA project owned by the workspace-agent tenant.
4. Open Integrations and choose AWS.
5. Fetch setup commands.
6. Enter the QA role ARN and region.
7. Verify AWS OIDC. The UI must show the AWS integration connected.
8. Enter the QA S3 bucket, CodeBuild project, ECR repository URI, and Lambda execution role ARN.
9. Validate storage. The UI must show storage is accessible.
10. Save configuration. The UI must show storage configured.
11. Refresh the page, reselect the project, and confirm AWS is still connected
    with the same bucket, CodeBuild project, ECR repository URI, and Lambda execution role ARN.

If verify fails with `InvalidIdentityToken` or `AccessDenied`, compare the live
runtime token claims returned by the setup/verify error with the IAM trust
policy. The `iss`, `sub`, and `aud` values are case-sensitive and must match
exactly.

The main open customer-vs-internal decision is whether DCF ships a standard
CodeBuild project template or requires each customer to create a compatible
project. For go-live consistency, DCF supplies the buildspec on every build and
customer-side overrides should be an enterprise escape hatch only.

## GCP WIF Frontend Runbook

Use this exact sequence for GCP onboarding.

### 0) Customer-side prerequisites

Before DCF onboarding starts, the customer must already have:

- a customer-owned Google service account that DCF will impersonate
- a customer-owned workload identity pool/provider in their own GCP account
- workload identity provider trust configured for the DCF runtime identity
- permission to update IAM on the target service account

Important boundary:

- DCF does not create the customer service account, workload identity pool, or
  workload identity provider in GCP.
- The connect step only stores references to those customer-managed resources.

### 1) Frontend call order

1. `POST /api/v1/projects/{projectId}/integrations/gcp/wif/connect`
2. Show the returned `nextStep.setupCommand` to the user and require them to
   run it in their GCP account.
3. Optional operator debug: `POST /api/v1/projects/{projectId}/integrations/gcp/wif/diagnostics`
4. `POST /api/v1/projects/{projectId}/integrations/gcp/wif/verify`

Important behavior:

- Both endpoints require `Authorization: Bearer <Firebase ID token>`.
- The diagnostics endpoint also requires `Authorization: Bearer <Firebase ID token>`.
- GCP WIF is customer-scoped. The workload identity target must come from the customer's GCP account, not from DCF's platform project.
- The verify and diagnostics steps read the mounted Kubernetes service account token from the running pod, exchange it against the customer-owned provider, call IAMCredentials directly to mint a short-lived token for the customer service account, and verify the target project is accessible.
- If direct IAMCredentials impersonation is denied, the backend retries through the configured DCF runtime service account delegate automatically.
- The backend persists the normalized WIF target on `application_data.public.project_integrations.config` and reuses it for storage access plus GCP deploy/undeploy commands.
- The generic `POST /api/v1/projects/{projectId}/integrations/gcp` service-account-key route is disabled.
- The optional diagnostics bucket-list step is debug-only because it requires broader `storage.buckets.list` permission than the normal deploy or bucket-check path.

### 2) Request contract

Canonical request shape:

```json
{
  "gcpProjectId": "customer-project-id",
  "serviceAccountEmail": "dcf-worker@customer-project-id.iam.gserviceaccount.com",
  "workloadIdentityProjectNumber": "123456789012",
  "workloadIdentityPool": "dcf-pool",
  "workloadIdentityProvider": "dcf-provider"
}
```

Rules:

- Frontend callers should send only the canonical split-field shape shown above.
- This is the cleanest contract because it is explicit, easier to validate, and keeps the identity-host project number, pool, and provider visibly separate from the deployment target project.
- `gcpProjectId` is the customer project where DCF will deploy or validate resources.
- `serviceAccountEmail` is the customer-created service account DCF will impersonate.
- `workloadIdentityProjectNumber`, `workloadIdentityPool`, and `workloadIdentityProvider` identify the customer-owned trust configuration.
- The identity-host project number may differ from `gcpProjectId` when the customer centralizes workload identity pools in a separate project.
- These fields reference resources the customer already created in GCP. DCF stores them; it does not provision them.
- `POST /integrations/gcp/wif/connect` and `POST /integrations/gcp/wif/verify` reject `workloadIdentityAudience`, `workloadIdentityProviderResource`, full pool resource names, and full provider resource names.
- For these public endpoints, `workloadIdentityPool` and `workloadIdentityProvider` must be the pool/provider IDs only, not pre-expanded resource paths.
- After validation, the backend normalizes the connected GCP integration into these stored fields:
  - `workload_identity_audience`
  - `workload_identity_provider_resource`
  - `workload_identity_project_number`
  - `workload_identity_pool`
  - `workload_identity_provider`

### 3) Stored integration config

Connected GCP WIF rows now persist these normalized fields:

- `project_id`
- `service_account_email`
- `auth_type = workload_identity_federation`
- `workload_identity_audience`
- `workload_identity_provider_resource`
- `workload_identity_project_number`
- `workload_identity_pool`
- `workload_identity_provider`

### 4) Customer account setup (exact)

Current DCF GCP onboarding uses a customer-owned workload identity pool and
provider plus a customer-owned service account.

For the onboarding step, the customer must grant
`roles/iam.workloadIdentityUser` on the customer service account to the
federated DCF principal.

This bootstrap is one-time per customer project/environment. After it is saved
on the DCF integration row, later verify and deploy actions reuse the same
trust until the customer changes project, service account, or workload identity
pool/provider.

Do not use these older bindings for the current onboarding flow:

- `--member="serviceAccount:flux-gsa-dcf-dev@aortem-prod.iam.gserviceaccount.com"`
- `--role="roles/iam.serviceAccountTokenCreator"`
- `--role="roles/iam.serviceAccountUser"`

Current DCF identity values:

- Development issuer:
  `https://container.googleapis.com/v1/projects/aortem-prod/locations/us-central1/clusters/aortem-infrastructure-core-new`
- Development subject:
  `system:serviceaccount:dartcloudfunctions-dev:flux-system-dartcloudfunctions-dev`
- Production issuer:
  `https://container.googleapis.com/v1/projects/aortem-prod/locations/us-central1/clusters/aortem-infrastructure-core-new`
- Production subject:
  `system:serviceaccount:dartcloudfunctions-prod:flux-system-dartcloudfunctions-prod`

Example customer-side Cloud Shell commands for development onboarding:

```bash
PROJECT_ID="venturseed-website-dev"
PROJECT_NUMBER="$(gcloud projects describe "$PROJECT_ID" --format='value(projectNumber)')"

CUSTOMER_SA="dcf-dev-1@venturseed-website-dev.iam.gserviceaccount.com"
POOL_ID="dcf-gke-pool"
PROVIDER_ID="dcf-gke-provider"

DCF_ISSUER="https://container.googleapis.com/v1/projects/aortem-prod/locations/us-central1/clusters/aortem-infrastructure-core-new"
DCF_SUBJECT="system:serviceaccount:dartcloudfunctions-dev:flux-system-dartcloudfunctions-dev"

gcloud services enable \
  iam.googleapis.com \
  iamcredentials.googleapis.com \
  sts.googleapis.com \
  --project="$PROJECT_ID"

gcloud iam workload-identity-pools create "$POOL_ID" \
  --project="$PROJECT_ID" \
  --location="global" \
  --display-name="DCF GKE Pool"

gcloud iam workload-identity-pools providers create-oidc "$PROVIDER_ID" \
  --project="$PROJECT_ID" \
  --location="global" \
  --workload-identity-pool="$POOL_ID" \
  --display-name="DCF Dev Provider" \
  --issuer-uri="$DCF_ISSUER" \
  --allowed-audiences="$DCF_ISSUER" \
  --attribute-mapping="google.subject=assertion.sub"

gcloud iam service-accounts add-iam-policy-binding \
  "$CUSTOMER_SA" \
  --role="roles/iam.workloadIdentityUser" \
  --member="principal://iam.googleapis.com/projects/$PROJECT_NUMBER/locations/global/workloadIdentityPools/$POOL_ID/subject/$DCF_SUBJECT"
```

After the customer completes those steps, DCF should store these values on the
integration:

- `gcpProjectId=venturseed-website-dev`
- `serviceAccountEmail=dcf-dev-1@venturseed-website-dev.iam.gserviceaccount.com`
- `workloadIdentityProjectNumber=1085359854476`
- `workloadIdentityPool=dcf-gke-pool`
- `workloadIdentityProvider=dcf-gke-provider`

Recommended standard contract for customer onboarding:

- Standardize on `workloadIdentityPool=dcf-gke-pool`
- Standardize on `workloadIdentityProvider=dcf-gke-provider`
- Recommend customer service-account IDs that follow `dcf-<environment>-1`
  such as `dcf-dev-1` and `dcf-prod-1`
- Expect these values to vary per customer:
  - `gcpProjectId`
  - `serviceAccountEmail`
  - `workloadIdentityProjectNumber`
- Only diverge from the standard pool/provider IDs when the customer already
  has approved existing workload identity resources to reuse.

Operational notes:

- The service-account binding lives on the service account IAM policy. Verify it
  under `IAM & Admin -> Service Accounts -> <service account> -> Permissions`.
- Required customer-project APIs for WIF bootstrap:
  - `iam.googleapis.com`
  - `iamcredentials.googleapis.com`
  - `sts.googleapis.com`
- The customer can host the workload identity pool in a separate identity-host
  project. In that case, `workloadIdentityProjectNumber` must be the numeric
  project number that owns the pool and provider, not necessarily the same value
  as `gcpProjectId`.
- If the pool or provider already exists, reuse the existing IDs instead of
  recreating them. The key requirement is that the provider trusts the DCF OIDC
  issuer, maps `google.subject=assertion.sub`, and the customer service account
  grants `roles/iam.workloadIdentityUser` to the matching `principal://...`
  member.
- Venturseed validation confirmed:
  - pool `dcf-gke-pool` is `ACTIVE`
  - provider `dcf-gke-provider` is `ACTIVE`
  - provider mapping is `google.subject: assertion.sub`
  - provider `issuerUri` and `allowedAudiences` both match the DCF development issuer
  - service account `dcf-dev-1@venturseed-website-dev.iam.gserviceaccount.com` has the required `roles/iam.workloadIdentityUser` binding
  - the required IAM, IAM Credentials, and STS APIs are enabled
- WIF bootstrap does not prove the full current GCP deployment path yet. The
  current runner also needs the separate customer-project permissions for Cloud
  Build, Artifact Registry, and the existing GKE rollout target.
- The current docs source for customer onboarding lives at
  `dartcloudfunctions/docs/components/dartcloudfunctions/modules/ROOT/pages/gcp-customer-workload-identity.adoc`.

Validation checklist after customer setup:

- `gcloud iam workload-identity-pools describe <pool> --project=<project> --location=global`
  should show the pool in `ACTIVE` state.
- `gcloud iam workload-identity-pools providers describe <provider> --project=<project> --location=global --workload-identity-pool=<pool>`
  should show:
  - provider in `ACTIVE` state
  - `attributeMapping.google.subject: assertion.sub`
  - `oidc.issuerUri` equal to the DCF runtime issuer for the target environment
  - `oidc.allowedAudiences` containing that same DCF runtime issuer value
- `gcloud iam service-accounts get-iam-policy <service-account> --project=<project>`
  should show the `roles/iam.workloadIdentityUser` binding for the matching
  federated `principal://...` member.
- `gcloud services list --enabled --filter="NAME:(iam.googleapis.com OR iamcredentials.googleapis.com OR sts.googleapis.com)"`
  should show all three bootstrap APIs enabled before DCF verification is
  attempted.

### 5) Runtime expectation

- Do not depend on one global `GCP_STS_AUDIENCE`, `GCP_PROJECT_NUMBER`, `GCP_WI_POOL`, or `GCP_WI_PROVIDER` for customer onboarding.
- The runner now passes the connected integration's provider resource and service account into the GCP shell deploy/undeploy scripts.
- Those scripts generate a temporary credential file with `gcloud iam workload-identity-pools create-cred-config` against the customer-owned provider before calling `gcloud`.
- GCS artifact downloads in the async runner also use the connected integration's GCP auth instead of assuming ambient platform access.
- Stored GCP service-account JSON keys, ADC fallback, and ambient `gcloud` auth are disabled for customer GCP integrations.
- Verification assumes the operator already ran the returned
  `roles/iam.workloadIdentityUser` binding command on the customer-owned target
  service account for the federated `principal://...` member.
- Apply that binding on the target service account's own allow policy, not as a
  project-level IAM role grant on the target service account principal.

### 5) Diagnostics contract

Use the diagnostics endpoint when you need proof of each hop in the auth chain
without exposing any raw tokens in the response.

Canonical request shape:

```json
{
  "gcpProjectId": "customer-project-id",
  "serviceAccountEmail": "dcf-worker@customer-project-id.iam.gserviceaccount.com",
  "workloadIdentityProjectNumber": "123456789012",
  "workloadIdentityPool": "dcf-pool",
  "workloadIdentityProvider": "dcf-provider",
  "bucketName": "optional-bucket-name",
  "includeBucketList": false
}
```

Rules:

- `bucketName` is optional and runs a bucket metadata check against the named bucket.
- `includeBucketList` is optional and should stay `false` unless you are explicitly debugging `storage.buckets.list`.
- Diagnostics returns structured steps for:
  - projected token load
  - STS exchange
  - IAMCredentials token minting
  - project access
  - optional bucket access
  - optional bucket listing

## Azure WIF Frontend Runbook

Use this exact sequence for Azure onboarding and optional resource deployment.

### 1) Frontend call order

The frontend should call these endpoints in order:

1. `POST /api/v1/projects/{projectId}/integrations/azure/wif/register`
2. Customer opens the returned `portalUrl` in Azure Portal and deploys the ARM template
3. `POST /api/v1/projects/{projectId}/integrations/azure/wif/verify`
4. Optional UI diagnostic: `GET /api/v1/projects/{projectId}/integrations/azure/resources/verify`
5. If ACR/App Service/App Service Plan are missing, call `POST /api/v1/projects/{projectId}/integrations/azure/resources/template`
6. Customer opens the returned `portalUrl` in Azure Portal and deploys `resources_arm.json`

Important behavior:

- `register`, `verify`, `resources/verify`, and `resources/template` require `Authorization: Bearer <Firebase ID token>`
- Both Azure Portal flows use DCF tokenized `template/{token}` URLs as the public template source
- Both tokenized template URLs are public-by-token and are used both by Azure Portal and as the manual fallback/debug URL
- If a tokenized portal link expires, call the matching protected endpoint again to mint a fresh link
- After a successful `register`, the frontend can call `verify` with an empty JSON body: `{}`

### 2) Frontend request/response contract

WIF register request:

```http
POST /api/v1/projects/{projectId}/integrations/azure/wif/register
Authorization: Bearer <Firebase ID token>
Content-Type: application/json
```

```json
{
  "tenantId": "986b2c32-bd00-4321-bb94-114576f34831",
  "clientId": "72ede01a-842c-4aa1-9700-9c41234d88b0",
  "subscriptionId": "85969bfc-81f8-49ae-b13f-9d3a8601f2dc",
  "resourceGroupName": "dartcloudfunctions"
}
```

The frontend must save these WIF response fields:

- `portalUrl`
- `templateUrl`
- `dcfCorrelationId`
- `integration.id`
- `integration.status`
- `integration.config.bootstrap_template_expires_at`

The frontend may display these response fields for diagnostics:

- `armParameters`
- `integration.config.verified_resources`
- `nextStep.verifyEndpoint`
- `nextStep.verifyBody`

What the frontend should do after WIF `register`:

1. Show a primary button that opens `portalUrl` in a new browser tab/window
2. Tell the user to complete the Azure Portal deployment before clicking verify
3. Keep `dcfCorrelationId` in UI state for support/debugging
4. Display `armParameters` so the user can copy them into the Azure deployment form if Azure Portal prompts for them. Older "customer App Registration client ID" wording in this repo is stale; the `clientId` persisted by DCF must match the Azure identity DCF will actually use for token exchange. In the current `bootstrap_arm.json` flow, that is the template-created managed identity client ID (`managedIdentityClientId` output).
5. Keep `templateUrl` available as a manual fallback for "Build your own template in the editor"

Verify request:

```http
POST /api/v1/projects/{projectId}/integrations/azure/wif/verify
Authorization: Bearer <Firebase ID token>
Content-Type: application/json
```

Preferred verify body after a successful register:

```json
{}
```

Why verify fallback exists:

- `register` already persists `tenantId`, `clientId`, `subscriptionId`, `resourceGroupName`, and `dcfCorrelationId` on `application_data.public.project_integrations.config`
- most verify clicks are simple "check the same onboarding I just started" retries
- allowing `{}` avoids forcing the frontend to resend unchanged values every time
- callers can still override one or more fields during support/debugging if a customer pasted the wrong value during register

Explicit verify body is still allowed:

```json
{
  "tenantId": "986b2c32-bd00-4321-bb94-114576f34831",
  "clientId": "72ede01a-842c-4aa1-9700-9c41234d88b0",
  "subscriptionId": "85969bfc-81f8-49ae-b13f-9d3a8601f2dc",
  "resourceGroupName": "dartcloudfunctions",
  "dcfCorrelationId": "a84e4718-963a-46ec-a612-337c3b52a751"
}
```

Expected verify success result:

- `success = true`
- `integration.status = connected`

Optional resource verification request:

```http
GET /api/v1/projects/{projectId}/integrations/azure/resources/verify
Authorization: Bearer <Firebase ID token>
```

Use `resources/verify` only after `verify` succeeds. This is for UI readiness diagnostics after Azure WIF is connected.

Azure resources template request:

```http
POST /api/v1/projects/{projectId}/integrations/azure/resources/template
Authorization: Bearer <Firebase ID token>
Content-Type: application/json
```

```json
{
  "region": "Canada Central"
}
```

The backend normalizes the preferred region to the ARM-compatible `location` value and injects it into `resources_arm.json` before Azure Portal loads the tokenized template URL.

Backend prerequisite:

- `DCF_AZURE_RESOURCES_TEMPLATE_URL` must point to the public base `resources_arm.json` template that DCF will fetch and re-serve through the tokenized template route
- `DCF_ARM_TEMPLATE_URL` must point to the public base `bootstrap_arm.json` template that DCF will fetch and re-serve through the tokenized template route
- `GKE_SERVICE_ACCOUNT_SUBJECT` should be set per environment so the backend injects the correct Kubernetes service account subject into `bootstrap_arm.json`
- Current stable base-template host for both dev and prod is `https://app.dartcloudfunctions.com/azure/`
- Dev and prod must differ through backend-injected values such as `GKE_SERVICE_ACCOUNT_SUBJECT`, not through ephemeral Firebase preview-channel template URLs

Save these response fields:

- `portalUrl`
- `templateUrl`
- `location`
- `integration.config.resources_template_expires_at`
- `integration.config.preferred_resource_location`

### 3) Azure Backend Resource And Permission Summary

This is the current Azure backend surface area in this repo. Use this section
when documenting what the DCF Azure identity needs after onboarding.

Implementation note:

- The current repo has one identity mismatch to keep in mind:
  - `register` and `verify` validate and persist a `clientId`
  - `frontend/public/azure/bootstrap_arm.json` creates a user-assigned managed identity and outputs `managedIdentityClientId`
  - those two values must refer to the same Azure runtime identity for WIF token exchange to work cleanly
  - treat older README/OpenAPI wording about "customer App Registration" as stale unless the template flow is updated to use an existing app registration instead of the template-created managed identity

Resources created by customer-run Azure Portal templates:

- `bootstrap_arm.json` creates or updates:
  - `Microsoft.Resources/tags` on the resource group
  - `Microsoft.ManagedIdentity/userAssignedIdentities`
  - `Microsoft.ManagedIdentity/userAssignedIdentities/federatedIdentityCredentials`
  - `Microsoft.Authorization/roleAssignments` at resource-group scope
- `bootstrap_arm.json` currently assigns the built-in `Contributor` role by default
- `resources_arm.json` optionally creates:
  - `Microsoft.ContainerRegistry/registries`
  - `Microsoft.Web/serverfarms`
  - `Microsoft.Web/sites`

Resources touched by the DCF backend today:

- Azure WIF `verify`:
  - ARM `GET /subscriptions/{sub}/resourcegroups/{rg}` to confirm the RG exists and read the `dcfCorrelationId` tag
  - Microsoft Graph `GET /servicePrincipals?$filter=appId eq '{clientId}'` to resolve the service principal object ID for audit storage
- Azure `resources/verify`:
  - ARM list-resources call against the resource group
  - reads whether ACR, App Service Plan, and App Service already exist
- Azure bucket validation endpoints:
  - ARM list storage accounts in the configured resource group
  - ARM read blob-container metadata under each candidate storage account
  - Blob data-plane `HEAD` against `https://<storage-account>.blob.core.windows.net/<container>?restype=container`
- Current async Azure deploy runner:
  - `az login --service-principal --federated-token`
  - `az account set --subscription`
  - `az acr build`
  - `az webapp config container set`
  - `az webapp restart`
  - verifies the configured App Service image via `linuxFxVersion`
  - does not create ACR/App Service/App Service Plan; the target Web App must already exist
  - if ACR admin credentials are disabled, the target Web App still needs existing ACR pull access or saved registry credentials
- Legacy or optional Azure code paths still present in the repo:
  - `AzureProvisioningService` can create and delete Storage Account, Application Insights, App Service Plan, and Function App resources
  - legacy `azure_deployer.dart` can run `az webapp config container set`

Permissions required by the Azure identity DCF uses:

- Azure RBAC on the target resource group:
  - simplest supported path is built-in `Contributor`
  - this is exactly what `bootstrap_arm.json` grants today
  - `Contributor` covers the current ARM read/list calls, ACR build submission, and the legacy ARM write/delete helpers still present in this repo
- Microsoft Graph application permission:
  - inference from current backend code: the verify flow requests a Graph token and calls `/v1.0/servicePrincipals`
  - least-privilege app permission is expected to be `Application.Read.All` with admin consent
  - this Graph permission is only needed because the backend currently stores `service_principal_object_id` for audit; if that lookup is removed, onboarding can be ARM-only

Additional permissions only when specific optional endpoints are used:

- Azure bucket validation (`/integrations/azure/bucket/*`):
  - management-plane read is already covered by RG-scoped `Contributor`
  - data-plane blob read still needs a storage data role
  - `Storage Blob Data Reader` is sufficient for the current read-only `HEAD` check
  - `Storage Blob Data Contributor` also works if the same identity must later write blob data
- Function uploads (`/api/v1/functions/upload/*`):
  - Azure Blob writes are data-plane operations, not ARM management-plane operations
  - `Storage Blob Data Contributor` is required on the target storage account or container
  - missing this role surfaces as `403 AuthorizationPermissionMismatch`
- Legacy backend-managed Function App lifecycle:
  - if `AzureProvisioningService` or legacy `azure_deployer.dart` is still used, the identity also needs write/delete coverage for `Microsoft.Storage/*`, `Microsoft.Insights/components/*`, and `Microsoft.Web/*`
  - built-in `Contributor` already satisfies that requirement

Custom role guidance:

- Customers who cannot allow built-in `Contributor` can replace it with a custom Azure RBAC role at resource-group scope
- the custom role must cover, at minimum, the operations DCF currently performs:
  - `Microsoft.Resources/subscriptions/resourceGroups/read`
  - `Microsoft.Resources/subscriptions/resourceGroups/resources/read`
  - `Microsoft.ContainerRegistry/registries/read`
  - `Microsoft.ContainerRegistry/registries/build/action`
  - `Microsoft.Web/serverfarms/read`
  - `Microsoft.Web/sites/read`
  - `Microsoft.Storage/storageAccounts/read`
  - `Microsoft.Storage/storageAccounts/blobServices/containers/read`
- if Azure bucket validation is required, pair that custom RBAC role with a storage data-plane role such as `Storage Blob Data Reader`
- if legacy provision/deprovision paths remain enabled, add write/delete actions for `Microsoft.Storage/storageAccounts`, `Microsoft.Insights/components`, `Microsoft.Web/serverfarms`, and `Microsoft.Web/sites`
- Azure RBAC custom roles do not replace Microsoft Graph consent; Graph application permissions are a separate admin step

Recommended internal summary for customer docs:

- simplest supported setup: allow the bootstrap template to assign RG-scoped `Contributor`, then grant the Azure identity `Application.Read.All` admin consent for Microsoft Graph
- stricter setup: customer creates a custom RG-scoped RBAC role plus Graph `Application.Read.All`, and optionally adds `Storage Blob Data Reader` if Azure container validation is used

### 4) APIDog sequence

Use APIDog in this order:

1. Run `POST /api/v1/projects/{projectId}/integrations/azure/wif/register`
2. Copy `portalUrl` from the response and open it in a browser
3. Complete the Azure Portal deployment
4. Run `POST /api/v1/projects/{projectId}/integrations/azure/wif/verify` with body `{}`
5. If needed, run `GET /api/v1/projects/{projectId}/integrations/azure/resources/verify`
6. If required resources are missing, run `POST /api/v1/projects/{projectId}/integrations/azure/resources/template`
7. Copy the returned `portalUrl` into a browser and complete the second Azure deployment

APIDog headers for protected Azure WIF endpoints:

```http
Authorization: Bearer <Firebase ID token>
Content-Type: application/json
```

APIDog register body:

```json
{
  "tenantId": "986b2c32-bd00-4321-bb94-114576f34831",
  "clientId": "72ede01a-842c-4aa1-9700-9c41234d88b0",
  "subscriptionId": "85969bfc-81f8-49ae-b13f-9d3a8601f2dc",
  "resourceGroupName": "dartcloudfunctions"
}
```

APIDog verify body:

```json
{}
```

APIDog resources template body:

```json
{
  "region": "Canada Central"
}
```

APIDog troubleshooting:

- `401 Missing Authorization header` on `register`, `verify`, or `resources/template`: the Firebase bearer token was not sent
- `401 Missing Authorization header` on `template/{token}`: the running backend is misconfigured; tokenized Azure template routes must remain public-by-token or Azure Portal cannot download the prefilled template
- `404` from `template/{token}`: token is wrong, project ID is wrong, or the tokenized link expired and must be regenerated from the matching protected endpoint
- `410` from `template/{token}`: token expired; run the matching protected endpoint again
- `403` from `verify`: wait about 5 minutes and retry; Azure RBAC propagation is eventually consistent

No structural SQL migration is required for this Azure client-ID change. The Azure integration already stores per-project metadata in `application_data.public.project_integrations.config`.

Existing Azure WIF rows created before the per-customer client-ID rollout must be invalidated with:

- `backend/internal-tooling/sql/migrations/2026-04-08_application_data_reset_azure_wif_client_ids.sql`

That data backfill clears stale env-sourced `client_id` values, drops the cached Azure service principal object ID, and moves those rows back to `pending_verification` so customers re-onboard with the correct Azure identity/client ID.

### 5) Cloud SQL Studio commands

Azure WIF requires `application_data.public.project_integrations`.

Run this bootstrap SQL in `application_data` if the table does not already exist:

- `backend/internal-tooling/sql/2026-03-27_application_data_public_schema_bootstrap.sql`

If you are setting up a clean non-live environment, use this current
application DB bootstrap set in `application_data`:

- `backend/internal-tooling/sql/2026-03-27_application_data_public_schema_bootstrap.sql`
- `backend/internal-tooling/sql/2026-03-27_application_data_create_notification_settings.sql`
- `backend/internal-tooling/sql/migrations/2026-05-23_application_data_create_ip_security_settings.sql`
- `backend/internal-tooling/sql/2026-03-27_dev_public_schema_runtime_grants.sql`

Cloud SQL Studio validation query in `application_data`:

```sql
SELECT
  current_database() AS db,
  to_regclass('public.projects') AS projects_tbl,
  to_regclass('public.functions') AS functions_tbl,
  to_regclass('public.project_integrations') AS project_integrations_tbl,
  to_regclass('public.dart_runtime_versions') AS dart_runtime_versions_tbl,
  to_regclass('public.ip_security_settings') AS ip_security_settings_tbl;
```

Expected result in `application_data`:

- `projects_tbl` is not null
- `functions_tbl` is not null
- `project_integrations_tbl` is not null
- `dart_runtime_versions_tbl` is not null
- `ip_security_settings_tbl` is not null

Inspect the Azure integration row after `register`:

```sql
SELECT
  id,
  project_id,
  provider,
  account_identifier,
  status,
  config->>'tenant_id' AS tenant_id,
  config->>'subscription_id' AS subscription_id,
  config->>'resource_group' AS resource_group,
  config->>'dcf_correlation_id' AS dcf_correlation_id,
  config->>'bootstrap_template_token' AS bootstrap_template_token,
  config->>'bootstrap_template_expires_at' AS bootstrap_template_expires_at,
  created_at,
  updated_at
FROM public.project_integrations
WHERE project_id = '<PROJECT_ID>'
  AND provider = 'azure'
ORDER BY updated_at DESC;
```

Expected row after `register`:

- `provider = 'azure'`
- `status = 'pending_verification'`
- `config.tenant_id` is populated
- `config.subscription_id` is populated
- `config.resource_group` is populated
- `config.dcf_correlation_id` is populated
- `config.bootstrap_template_token` is populated
- `config.bootstrap_template_expires_at` is populated

Inspect the Azure integration row after `verify`:

```sql
SELECT
  id,
  project_id,
  provider,
  status,
  config->>'tenant_id' AS tenant_id,
  config->>'subscription_id' AS subscription_id,
  config->>'resource_group' AS resource_group,
  config->>'dcf_correlation_id' AS dcf_correlation_id,
  config->>'service_principal_object_id' AS service_principal_object_id,
  config->'verified_resources' AS verified_resources,
  updated_at
FROM public.project_integrations
WHERE project_id = '<PROJECT_ID>'
  AND provider = 'azure'
ORDER BY updated_at DESC;
```

Expected row after `verify`:

- `status = 'connected'`
- `service_principal_object_id` is populated when Graph lookup succeeds
- `verified_resources` may be present after resource verification

No manual SQL `INSERT` or `UPDATE` is required for normal Azure WIF onboarding. The backend writes the `project_integrations` row during `register` and updates it during `verify`.

## Dart Runtime Policy

Dart runtime policy is database-driven and enforced at both the function-authoring
and deployment layers.

- Source of truth: `application_data.public.dart_runtime_versions`
- Supported public selection window: only Dart `N` and `N-1`
- Lifecycle data stored per runtime:
  - `released_at`
  - `deprecation_announced_at`
  - `block_new_deploys_after`
  - `disable_execution_after`
- Function create/save/update only accept the currently selectable runtime set
- Empty runtime input is normalized to the current default runtime
- Deployment validates the function runtime against lifecycle policy
- Deployment also validates `pubspec.yaml environment.sdk` against the allowed
  runtime windows and the selected runtime version

Public runtime metadata endpoints:

- `GET /api/v1/runtimes`
  - canonical runtime lifecycle catalog for frontend selectors and operator UX
- `GET /api/v1/runtime-versions`
  - legacy alias that returns the same runtime catalog payload

Current runtime catalog response shape:

- `default`
  - current default runtime version
- `supported`
  - the only runtimes selectable for new function drafts (`N` and `N-1`)
- `deprecating`
  - older runtimes still within the 60/90-day retirement window
- `disabled`
  - retired runtimes that can no longer execute
- each runtime entry now includes:
  - `status`
  - `supportPhase`
  - `selectable`
  - `deployable`
  - `executable`
  - lifecycle dates
  - days remaining until deploy block / execution disable

Repo SQL sources:

- bootstrap:
  - `backend/internal-tooling/sql/2026-03-09_application_data_create_dart_runtime_versions.sql`
- lifecycle migration:
  - `backend/internal-tooling/sql/migrations/2026-04-18_application_data_add_dart_runtime_lifecycle_policy.sql`

Seeded non-live runtime policy in repo source:

- `3.12.2`
  - default supported runtime
- `3.11.0`
  - previous supported runtime
- `3.9.0`
  - disabled example runtime with completed deprecation window

Keep the runtime table manually maintained as Dart releases move forward. When a
new Dart `N` ships, update the table so:

- the new `N` becomes the default supported runtime
- the previous `N` remains selectable as `N-1`
- the previous `N-1` gets `deprecation_announced_at`,
  `block_new_deploys_after`, and `disable_execution_after`

## Clean-Start Invitation Runbook (Cloud SQL Studio + APIDog)

Use this when resetting environments that are not yet live.

### 1) Cloud SQL Studio: enforce DB split

Run in `application_data`:

```sql
BEGIN;

DROP TABLE IF EXISTS public.admin_invitations;
DROP TABLE IF EXISTS public.user_invitations;

DROP INDEX IF EXISTS public.idx_users_invite_token;
ALTER TABLE IF EXISTS public.users
  DROP COLUMN IF EXISTS invite_token,
  DROP COLUMN IF EXISTS invite_expires_at;

COMMIT;
```

Run in `user_profiles`:

```sql
BEGIN;

ALTER TABLE public.user_invitations
  DROP CONSTRAINT IF EXISTS user_invitations_role_check;

ALTER TABLE public.user_invitations
  ADD CONSTRAINT user_invitations_role_check
  CHECK (role IN ('admin', 'editor', 'viewer'));

DROP INDEX IF EXISTS idx_user_invitations_pending_email;
DROP INDEX IF EXISTS idx_user_invitations_pending_token;

CREATE UNIQUE INDEX IF NOT EXISTS uq_user_invitations_pending_email
  ON public.user_invitations (tenant_id, LOWER(email))
  WHERE accepted_at IS NULL;

CREATE INDEX IF NOT EXISTS idx_user_invitations_pending_token
  ON public.user_invitations (token, expires_at)
  WHERE accepted_at IS NULL;

DROP INDEX IF EXISTS idx_users_invite_token;
ALTER TABLE public.users
  DROP COLUMN IF EXISTS invite_token,
  DROP COLUMN IF EXISTS invite_expires_at;

DROP TABLE IF EXISTS public.admin_invitations;

COMMIT;
```

### 2) Validate table placement (must pass)

Run in each DB (`user_profiles` and `application_data`):

```sql
SELECT
  current_database() AS db,
  to_regclass('public.users') AS users_tbl,
  to_regclass('public.user_invitations') AS user_inv_tbl,
  to_regclass('public.admin_invitations') AS admin_inv_tbl;
```

Expected results:

- `user_profiles`: `users_tbl` and `user_inv_tbl` are non-null; `admin_inv_tbl` is null.
- `application_data`: `user_inv_tbl` and `admin_inv_tbl` are null.

Validate tenant identity rollout:

```sql
SELECT
  to_regclass('public.tenants') AS tenants_tbl;
```

Run in `user_profiles`:

```sql
SELECT
  COUNT(*) AS total_users,
  COUNT(*) FILTER (WHERE tenant_id IS NOT NULL) AS users_with_tenant_id
FROM public.users;
```

Run this membership migration in `user_profiles` before enabling multi-org
invites for existing users:

- `backend/internal-tooling/sql/migrations/2026-04-01_user_profiles_rebuild_tenant_users_for_multi_org_membership.sql`

Validate the rebuilt membership table:

```sql
SELECT
  COUNT(*) AS memberships,
  COUNT(DISTINCT tenant_id) AS tenant_count,
  COUNT(DISTINCT user_id) AS user_count
FROM public.tenant_users;
```

### 3) Optional owner/admin seed (user_profiles)

Replace values and run in `user_profiles`:

```sql
INSERT INTO public.users (
  uid,
  email,
  name,
  role,
  is_active,
  created_at,
  updated_at
) VALUES (
  'REPLACE_FIREBASE_UID',
  'REPLACE_EMAIL',
  'Owner',
  'admin',
  true,
  NOW(),
  NOW()
)
ON CONFLICT (uid) DO UPDATE
SET
  email = EXCLUDED.email,
  name = EXCLUDED.name,
  role = EXCLUDED.role,
  is_active = true,
  updated_at = NOW();
```

### 4) APIDog cleanup/import checklist

Canonical OpenAPI sources:

- Product API: `backend/internal-tooling/apidog/dartcloudfunctions.openapi.yaml`
- Admin API: `backend/internal-tooling/apidog/dcf-admin-api.openapi.yaml`

Invitation contract rules:

- Keep only user invite routes:
  - `POST /api/v1/invite`
  - `GET /api/v1/invite/validate`
  - `POST /api/v1/invite/accept`
  - `POST /api/v1/invite/resend`
  - `DELETE /api/v1/invite`
  - `GET /api/v1/invites/pending`
- Keep the member lifecycle route:
  - `DELETE /api/v1/users/{uid}`
- Keep one invitation tag: `Users/Invitations`.
- Remove legacy admin invitation routes/folders if they appear in APIDog after import.
- Do not mark invitation APIs as deprecated in clean-start environments.
- `POST /api/v1/invite/accept` returns the standard response wrapper:
  `{"status":"success","data":{...},"message":"..."}`
- Invite accept tenant and organization timestamps must be ISO-8601 strings, never raw `DateTime` values.
- `GET /api/v1/invite/validate` is public and must not require `Authorization`.
- Authenticated tenant-scoped member management endpoints may include
  `X-Tenant-ID` when the caller belongs to more than one tenant.
- Add `GET /api/v1/me/tenants` to the imported spec for tenant switcher support.

### 5) Smoke test after deploy

1. Send invite from UI (`POST /api/v1/invite`).
2. Validate token (`GET /api/v1/invite/validate?token=...`).
3. Accept invite (`POST /api/v1/invite/accept`) using Firebase-authenticated UID from frontend.
   Confirm the response includes `status: success` and serialized tenant timestamp strings.
4. Confirm pending list updates (`GET /api/v1/invites/pending`).
5. Confirm active members list updates (`GET /api/v1/team/members`).
6. Confirm tenant memberships list updates (`GET /api/v1/me/tenants`).
7. Remove a member with `DELETE /api/v1/users/{uid}` and confirm:
   - the user disappears from the current tenant member list
   - the user remains active if they still belong to another tenant
   - the user is denied only when they have no memberships left
8. Verify invite rows appear in `user_profiles.public.user_invitations`.
9. Verify membership rows appear in `user_profiles.public.tenant_users`.

### 6) DB ownership and access baseline (recommended)

Use a non-human owner role and grant users/service accounts access through role membership.

- Shared owner role: `dcf_schema_owner`
- Apply to both DBs: `user_profiles`, `application_data`

Current target state:

- Public tables are owned by `dcf_schema_owner`.
- Runtime principals have CRUD on tables/sequences/functions.
- Future objects created by `postgres` inherit default grants.

Owner verification query (run in each DB):

```sql
SELECT c.relname AS table_name, pg_get_userbyid(c.relowner) AS owner
FROM pg_class c
JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname='public' AND c.relkind IN ('r','p')
ORDER BY c.relname;
```

## High-Level Architecture

1. Frontend submits a deployment request.
2. Backend stores a row in `deployments` with status `queued`.
3. In-process runner claims queued jobs and executes `functions/deploy.sh`.
4. Backend writes status transitions + append-only `deployment_events`.
5. Frontend polls deployment status and events until terminal state.

## Function API Map and Lifecycle

This is the practical API flow for authoring a function, uploading supporting files, starting deployment, and tracking status.

### 1) Editor bootstrap and metadata

Use these APIs before saving or deploying a function:

- `GET /api/v1/functions/trigger-types`
  - Returns the supported trigger catalog shown in the frontend.
  - This is currently a static backend catalog, not a database lookup.
  - Current supported values are `public` and `private`.
  - The visible `public`/`private` trigger selector is the source of truth for
    function access. Function create/update persists the same normalized value
    to both `trigger_type` and `access_management`.
- `GET /api/v1/runtimes`
  - Returns the canonical Dart runtime lifecycle catalog.
  - `supported` contains the only selectable runtimes for new function drafts.
  - `deprecating` contains older runtimes that may still execute temporarily but are not selectable.
- `GET /api/v1/runtime-versions`
  - Legacy alias for the same runtime catalog payload.
- `GET /api/v1/projects/{projectId}/integrations`
  - Returns connected cloud providers and their current config for the selected project.
- `GET /api/v1/projects/{projectId}/integrations/{provider}`
  - Use provider-specific integration endpoints to determine whether deployment auth and storage have been configured.

### 2) File authoring and storage

These APIs stage source/config files in the customer's connected storage provider before deployment:

- `POST /api/v1/functions/upload/code`
  - Uploads a Dart source file via `multipart/form-data`.
- `POST /api/v1/functions/upload/docker`
  - Uploads a Dockerfile via `multipart/form-data`.
- `POST /api/v1/functions/upload/yaml`
  - Uploads a YAML file such as `pubspec.yaml` via `multipart/form-data`.
- `POST /api/v1/functions/get-file`
  - Reads back a previously uploaded file.

Current upload contract for `/upload/code`, `/upload/docker`, and `/upload/yaml`:

- Content type must be `multipart/form-data`.
- Send the source file in a single file field named `file`.
- Send `projectId` as a text field in the same multipart payload.
- Optional text fields are `provider`, `bucketName`, and `fileName`.
- The backend returns `415 Unsupported Media Type` for non-multipart requests.
- The backend returns `400 Bad Request` when `projectId` or `file` is missing.
- Azure uploads require the connected identity to have `Storage Blob Data Contributor` on the target storage account or container.
- When Azure Blob Storage rejects the write with `AuthorizationPermissionMismatch`, the API returns `403 Forbidden` with an RBAC-focused remediation message.

Example:

```bash
curl -X POST "$API_BASE_URL/api/v1/functions/upload/code" \
  -H "Authorization: Bearer $ID_TOKEN" \
  -F "projectId=proj_123" \
  -F "provider=gcp" \
  -F "file=@main.dart;type=text/plain"
```

Current storage routing behavior:

- If the project has exactly one connected storage integration with a configured bucket/container, uploads go there automatically.
- Supported provider keys are:
  - `aws` for AWS S3
  - `gcp` for Google Cloud Storage
  - `azure` for Azure Blob Storage
- If multiple connected storage integrations exist, the request must include `provider`.
- If no connected integration exists, `bucketName` still supports the legacy direct GCP storage path.

Recommended frontend usage:

- upload `code`, `Dockerfile`, and `pubspec.yaml` first
- save the returned `storagePath`
- store those paths on the function record or use them when preparing the deployment artifact

### 3) Draft creation and editing

Use these APIs to create and maintain the function record itself:

- `POST /api/v1/functions`
  - Creates a new function in draft status.
- `POST /api/v1/functions/save`
  - Saves a function draft. This is effectively a draft-oriented alias of create.
- `PUT /api/v1/functions/update`
  - Updates an existing function record.

The function payload can include inline file contents today:

- `code_file`
- `docker_file`
- `pubspec_yaml`

But for the current storage-aware flow, the cleaner frontend pattern is:

1. upload files through the file-upload APIs
2. keep the returned storage paths in frontend state
3. create or update the function record
4. build the deployment request from the saved function plus staged artifact inputs

### 4) Function listing and editor state refresh

Use these APIs to populate project and tenant views:

- `GET /api/v1/functions/{projectId}`
  - Full project function list.
- `GET /api/v1/functions/{projectId}/non-draft`
  - Filters out draft functions.
- `GET /api/v1/functions/{projectId}/deployed`
  - Functions already deployed for the project.
- `GET /api/v1/functions/tenant/all`
  - Cross-project tenant function list.
- `GET /api/v1/functions/list-by-status?status=...`
  - Filters tenant functions by deployment status.
- `DELETE /api/v1/functions/{fnId}`
  - Deletes a tenant-owned function when it is still safe to remove.
  - Current backend rule: delete is allowed for draft or failed functions only.
  - Stored path-based artifacts in GCS, S3, and Azure Blob are deleted before the function row is removed.
  - Delete is also blocked when the latest deployment row for that function is still queued, running, deploying, or already live.
  - Runtime deployment teardown is not modeled through this endpoint. Remove the live deployment first, then delete the function.

### 5) Analytics and status summary

Use these APIs to render counters and health cards:

- `GET /api/v1/functions/usage?projectId=...`
  - Usage and plan-limit view for the selected project.
- `GET /api/v1/functions/{projectId}/summary`
  - Project-level summary counts.
- `GET /api/v1/functions/summary`
  - Tenant-wide summary counts.

### 6) Deployment start

There is one supported deployment entry pattern:

- `POST /api/v1/projects/{projectId}/deployments`
  - Canonical async deployment API with queued job tracking and event timeline.

For frontend implementation, use the async project deployment flow:

1. ensure storage and provider integrations are connected
2. create or update the draft function via `POST /api/v1/functions` or `PUT /api/v1/functions/update`
3. send the deployment request to `POST /api/v1/projects/{projectId}/deployments`
4. include explicit `artifactFiles` or `artifactUri` in that request
5. poll deployment status and events until terminal state

### 7) Deployment tracking

Use these APIs after deployment is queued:

- `GET /api/v1/projects/{projectId}/deployments/{deploymentId}`
  - Current deployment status row.
  - The `metadata.resourceRefs` block is the canonical persisted record of remote runtime identifiers used for future undeploy.
- `POST /api/v1/projects/{projectId}/deployments/{deploymentId}/undeploy`
  - Queues runtime teardown for an existing live deployment.
- `GET /api/v1/projects/{projectId}/deployments/{deploymentId}/events`
  - Ordered deployment event timeline.
- `GET /api/v1/deploy/status`
  - Ops/runner health and aggregate status counts.

The expected frontend polling loop is:

1. create deployment
2. store `deploymentId`
3. poll status
4. poll events
5. stop on terminal states: `succeeded`, `failed`, `cancelled`

For teardown, use:

1. call `POST /api/v1/projects/{projectId}/deployments/{deploymentId}/undeploy`
2. store the returned undeploy `deploymentId`
3. poll status + events for that undeploy operation
4. stop on terminal states: `undeploy_succeeded`, `undeploy_failed`

### 8) Retired legacy deployment callbacks

The old function webhook lifecycle is retired before go-live. These endpoints
now return `410 Gone` with `LEGACY_DEPLOYMENT_LIFECYCLE_RETIRED`:

- `POST /api/v1/functions/webhooks/create-docker`
- `POST /api/v1/functions/webhooks/create-deployment`
- `POST /api/v1/functions/webhooks/function-logs`
- `POST /api/v1/functions/{functionId}/deploy`

Use the async deployment lifecycle instead. The backend runner records
deployment state, endpoint/image metadata, failure details, deployment events,
and lifecycle notifications from the `deployments` table flow.

### End-to-End Recommended Frontend Sequence

1. Load triggers, runtimes, project integrations, and current project functions.
2. If the project has more than one connected storage provider, require the user to choose one.
3. Upload `main.dart`, `Dockerfile`, and `pubspec.yaml` through the file upload APIs.
4. Create or update the function draft.
5. Build the deployment request using the selected provider, target config, auth config, and explicit `artifactFiles` or `artifactUri`.
6. Call `POST /api/v1/projects/{projectId}/deployments`.
7. Poll deployment status and deployment events.
8. Refresh function lists and project summary cards when deployment reaches a terminal state.

Current wizard rollout note:

- The StepFour frontend flow now saves the draft function first, then calls `POST /api/v1/projects/{projectId}/deployments` with explicit `artifactFiles.code_file`, `artifactFiles.docker_file`, and `artifactFiles.pubspec_yaml`.
- Do not rely on the function row as the primary deployment artifact source for new frontend work.

### Undeploy Flow

Use this flow before deleting a live function:

1. Load the current live deployment with `GET /api/v1/projects/{projectId}/deployments/{deploymentId}`.
2. Call `POST /api/v1/projects/{projectId}/deployments/{deploymentId}/undeploy`.
3. Poll the new undeploy operation via status + events.
4. On `undeploy_succeeded`, the backend clears the live endpoint, marks the source deployment as `undeployed`, and resets the function row to a non-live state.
5. Only after that should the frontend offer final delete.

### Delete Function Flow

Use this flow for removing a function from the dashboard:

1. Show the current function list with `GET /api/v1/functions/{projectId}` or `GET /api/v1/functions/tenant/all`.
2. When the user clicks delete, confirm the action in the UI.
3. Call `DELETE /api/v1/functions/{fnId}`.
4. On `200`, remove the function from the current UI state and refresh project summary cards if needed.
5. On `403`, the function does not belong to the caller's tenant.
6. On `404`, the function no longer exists.
7. On `409`, the function is still active, deployed, or otherwise not safe to delete yet.

Current delete behavior:

- If `code_file`, `docker_file`, or `pubspec_yaml` contains a stored artifact path (`gs://`, `s3://`, or Azure Blob URL), the backend deletes that object before deleting the function row.
- Inline file contents are not treated as cloud artifacts and are simply removed with the function row.
- Functions that are deploying, built/live, or already bound to an endpoint still return `409`.
- The latest row in `deployments` is also checked. If it is still queued, running, deploying, or live, delete returns `409` until that deployment lifecycle is torn down separately.

## API Endpoints (Frontend Contract)

All routes are mounted under `/api/v1` and protected by Firebase auth middleware.

### 1) Create Deployment

- Method: `POST`
- Path: `/api/v1/projects/{projectId}/deployments`
- Returns: `202 Accepted` when queued

Required JSON fields:

- `functionId` (`string`)
- `provider` (`"aws" | "azure" | "gcp"`)

Optional JSON fields:

- `hostingModel` (`string`, optional metadata label)
  - if omitted, the backend defaults it by provider:
    - Azure: `app_service_container`
    - AWS: `lambda`
    - GCP: `gke`
  - legacy Azure value `aca_functionapp` is still accepted and normalized to `app_service_container`
- `clientRequestId` (`string`, unique idempotency key)
- `target` (`object`) provider-specific infra target
- `auth` (`object`) provider auth values (dynamic, per deployment/project)
- `metadata` (`object`) free-form, also used as fallback source
- `artifactFiles` (`object`) explicit per-file artifact references; preferred over function-record fallback
  - `artifactFiles.code_file` (`string`) inline Dart source or stored artifact path
  - `artifactFiles.docker_file` (`string`) inline Dockerfile content or stored artifact path
  - `artifactFiles.pubspec_yaml` (`string`) inline `pubspec.yaml` content or stored artifact path
- `artifactUri` (`string`) preferred artifact locator (`gs://`, `https://`, local path)
- `artifactBucket`, `artifactObjectPath`, `artifactSha256`, `artifactSizeBytes` (tracking fields)

Operational note:

- Set `DCF_DEPLOYMENT_STRICT_ARTIFACTS=true` to disable function-record artifact fallback. In strict mode, each deployment request must provide a valid `artifactUri` or complete `artifactFiles`.

Example request (Frontend explicit artifactFiles):

```json
{
  "functionId": "fn_123",
  "provider": "azure",
  "clientRequestId": "deploy-2026-04-15T09:36:20Z-fn_123",
  "artifactFiles": {
    "code_file": "import 'dart:convert';\n\nvoid main() {\n  print(jsonEncode({'ok': true}));\n}\n",
    "docker_file": "FROM dart:stable\nWORKDIR /app\nCOPY . .\nCMD [\"dart\", \"main.dart\"]\n",
    "pubspec_yaml": "name: fn_123\npublish_to: \"none\"\nenvironment:\n  sdk: \">=3.12.2 <3.13.0\"\ndependencies:\n  shelf: ^1.4.0\n"
  }
}
```

Use the runtime window that matches the saved function runtime. For example,
runtime `3.12.2` should use `environment.sdk: ">=3.12.2 <3.13.0"`.

Example request (AWS):

```json
{
  "functionId": "fn_123",
  "provider": "aws",
  "clientRequestId": "deploy-2026-03-04T14:20:00Z-fn_123",
  "target": {
    "region": "us-east-1",
    "bucket": "dcf-customer-builds",
    "codebuildProject": "dcf-customer-project",
    "ecrRepositoryUri": "123456789012.dkr.ecr.us-east-1.amazonaws.com/dcf-lambda-repo",
    "lambdaExecutionRoleArn": "arn:aws:iam::123456789012:role/lambda-execution-role"
  },
  "auth": {
    "roleArn": "arn:aws:iam::123456789012:role/dcf-deploy-role"
  },
  "artifactUri": "gs://dcf-artifacts/proj_abc/fn_123/build-20260304.zip"
}
```

Example request (Azure):

```json
{
  "functionId": "fn_123",
  "provider": "azure",
  "hostingModel": "app_service_container",
  "target": {
    "subscriptionId": "00000000-0000-0000-0000-000000000000",
    "resourceGroup": "rg-dcf-customer",
    "acrName": "acrdcfcustomer",
    "containerAppName": "AsDcfTest",
    "repository": "asdcftest"
  },
  "auth": {
    "tenantId": "11111111-1111-1111-1111-111111111111",
    "clientId": "22222222-2222-2222-2222-222222222222"
  },
  "artifactUri": "gs://dcf-artifacts/proj_abc/fn_123/build-20260304.zip"
}
```

Example request (GCP):

```json
{
  "functionId": "fn_123",
  "provider": "gcp",
  "target": {
    "projectId": "customer-gcp-project",
    "region": "us-central1",
    "artifactRepository": "dcf-functions",
    "namespace": "customer-runtime",
    "deploymentName": "fn-123",
    "containerName": "function",
    "serviceName": "fn-123",
    "rolloutTimeoutSeconds": 600
  },
  "artifactUri": "gs://dcf-artifacts/proj_abc/fn_123/build-20260304.zip"
}
```

Success response (`202`):

```json
{
  "success": true,
  "deploymentId": "f9bc2f0f-b425-4fd2-96ca-1133d5495d7e",
  "status": "queued",
  "message": "Deployment accepted and queued."
}
```

Provider notes:

- For Azure, `deployment.succeeded` means the runner finished the ACR build, updated the target App Service container image, restarted the app, and verified `linuxFxVersion`.
- Azure container pull/startup can still continue asynchronously after the restart.
- If the Azure image reference updates correctly but the app still does not start, verify the Web App can pull from ACR:
  - either ACR admin credentials are enabled and supplied by the runner
  - or the Web App already has saved registry credentials / managed identity with `AcrPull`

Idempotency conflict:

- Duplicate `clientRequestId` returns `409`.

### 2) Get Deployment Status

- Method: `GET`
- Path: `/api/v1/projects/{projectId}/deployments/{deploymentId}`
- Returns: deployment row including current status + diagnostics.

### 3) Queue Undeploy

- Method: `POST`
- Path: `/api/v1/projects/{projectId}/deployments/{deploymentId}/undeploy`
- Returns: `202 Accepted` when runtime teardown is queued

Behavior:

- accepts only live deployments
- creates a new lifecycle row in `deployments` with status `undeploy_queued`
- runner advances it through `undeploying -> undeploy_succeeded | undeploy_failed`
- on success, the original live deployment row is marked `undeployed`

### 4) Get Deployment Events

- Method: `GET`
- Path: `/api/v1/projects/{projectId}/deployments/{deploymentId}/events?limit=100`
- `limit` range: `1..1000`
- Returns event timeline in ascending `created_at`.

### 5) Runner Health / Aggregate Status (Ops)

- Method: `GET`
- Path: `/api/v1/deploy/status`
- Returns runner config/state + deployment status counts.

## Frontend Flow (What To Implement)

1. User clicks deploy in frontend.
2. Frontend builds/stages artifact and uploads zip to GCS.
3. Frontend calls create endpoint with:
   - `functionId`, `provider`
   - `target` for provider
   - `auth` for provider (dynamic values)
   - `artifactUri`
   - optional `clientRequestId` for idempotency
4. Frontend starts polling:
   - `GET /projects/{projectId}/deployments/{deploymentId}`
   - `GET /projects/{projectId}/deployments/{deploymentId}/events`
5. Frontend stops polling on terminal states:
   - `succeeded`, `failed`, `cancelled`

Undeploy polling terminal states:

- `undeploy_succeeded`
- `undeploy_failed`

Polling recommendation:

- Every 2-4 seconds during active states.
- Backoff to 5-10 seconds after 60 seconds.

## Status Model

`deployments.status` supports:

- `queued`
- `artifact_staged`
- `running`
- `building`
- `pushing`
- `deploying`
- `succeeded`
- `failed`
- `cancelled`
- `undeploy_queued`
- `undeploying`
- `undeploy_succeeded`
- `undeploy_failed`

`deployments.metadata.resourceRefs` is the canonical persisted runtime reference block. It is populated after successful deploy and then used by undeploy so teardown does not have to guess remote names from frontend input.

Current runner path typically uses:

- `queued -> running -> artifact_staged -> building -> deploying -> succeeded|failed`
- `undeploy_queued -> undeploying -> undeploy_succeeded|undeploy_failed`

## Event Model

`deployment_events` is append-only with:

- `event_type` (for example: `deployment.queued`, `deployment.started`, `deployment.building`, `deployment.succeeded`, `deployment.failed`, `undeploy.queued`, `undeploy.started`, `undeploy.succeeded`, `undeploy.failed`)
- `level` (`debug | info | warn | error`)
- `message`
- `details` (JSON)

Use events for user-facing progress text and troubleshooting.

## Dynamic Auth and Config Resolution

The runner resolves values from multiple sources. Prefer passing dynamic per-project/per-deployment values, not one global pod value for every customer.

### Azure required deploy-time values

- `subscriptionId`
- `resourceGroup`
- `acrName`
- `appName` (or `containerAppName`)
- `tenantId`
- `clientId`

Optional Azure deploy-time value:

- `repository`
  - ACR image repository name.
  - If omitted, the backend derives it from `appName` / `containerAppName` and sanitizes it to a valid lowercase Docker repository.
  - `appName` remains the Azure runtime target name and is not used as the Docker repository verbatim.

### AWS required deploy-time values

- `region`
- `bucket`
- `codebuildProject`
- `ecrRepositoryUri`
- `lambdaExecutionRoleArn`
- `roleArn`

### Resolution behavior

- `target` and `auth` are merged into `metadata`.
- Runner reads deployment row + metadata + connected `project_integrations.config`.
- Runner injects provider env vars into `deploy.sh` process via `extraEnv`.
- Env fallback from parent process still applies (`includeParentEnvironment: true`).

## Secret Manager vs Dynamic Values

Use this split:

- Keep static platform config in GCP env/Secret Manager (runner toggles, token file paths, etc).
- Keep customer/project-specific values dynamic in DB/request payload (`auth`/`target`).
- Resolve the active environment/project from runtime env first.
  Set `FIREBASE_PROJECT_ID` and `PROJECT_ID` explicitly in the pod/container
  env for each environment (`dartcloudfunctions-dev`, `dartcloudfunctions-prod`).
  Secret Manager should store values for that project; it should not be used to
  decide which project the workload is running in.

Recommended ownership:

- Dynamic per deployment/project:
  - `AWS_ROLE_ARN`
  - `AZURE_TENANT_ID`
  - `AZURE_CLIENT_ID`
- Static per workload/pod:
  - `AWS_WEB_IDENTITY_TOKEN_FILE` (path to mounted token)
  - `AZURE_FEDERATED_TOKEN_FILE` (path to mounted token)
  - `DCF_DEPLOYMENT_RUNNER_ENABLED`
  - `DCF_DEPLOYMENT_SUBMISSIONS_ENABLED`
  - `DCF_DEPLOYMENT_RUNNER_POLL_SECONDS`
  - `DCF_DEPLOYMENT_RUNNER_BATCH_SIZE`
  - `DCF_DEPLOYMENT_LONG_RUNNING_SECONDS` (default `300`)
  - `DCF_DEPLOYMENT_SCRIPT_TIMEOUT_SECONDS` (default `480`)

Notes:

- Token file paths are usually not secrets; they are filesystem mount paths.
- `deploy.sh` still requires AWS/Azure env vars at execution time, and runner now provides dynamic overrides for role/tenant/client when supplied.
- Do not set `AZURE_CLIENT_ID` or `AZURE_TENANT_ID` as static pod/bootstrap env vars for the API workload. They are dynamic customer values stored on the Azure integration row and injected only into the per-deployment runner process.
- Preview backends must set `DCF_DEPLOYMENT_RUNNER_ENABLED=false` and
  `DCF_DEPLOYMENT_SUBMISSIONS_ENABLED=false`. External cloud identities trust
  stable dev/prod service-account subjects, not ephemeral preview namespace
  subjects. Feature-branch frontend QA for real AWS/Azure/GCP deployment
  submissions should route deployment lifecycle calls to the stable dev backend
  with `NUXT_PUBLIC_DEPLOYMENT_API_BASE_URL`.
- Deployment runners emit a `deployment.long_running` warning event after
  `DCF_DEPLOYMENT_LONG_RUNNING_SECONDS` and fail with
  `DEPLOYMENT_MONITORING_TIMEOUT` if the provider command does not reach a
  terminal status before `DCF_DEPLOYMENT_SCRIPT_TIMEOUT_SECONDS`.
- DartCloudFunctions consumes IntelliToggle as an external OAuth2 client. Create
  the client in the public IntelliToggle app, then store the generated values in
  this workload's GCP Secret Manager. Do not seed IntelliToggle credentials with
  direct database edits.
- Required IntelliToggle bootstrap secrets:
  - `INTELLITOGGLE_API_URL`
  - `INTELLITOGGLE_CLIENT_ID`
  - `INTELLITOGGLE_CLIENT_SECRET`
  - `INTELLITOGGLE_ADMIN_CLIENT_ID`
  - `INTELLITOGGLE_ADMIN_CLIENT_SECRET`
  - `INTELLITOGGLE_TENANT_ID`
  - `INTELLITOGGLE_PROJECT_ID`
  - `INTELLITOGGLE_ENVIRONMENT`
- The runtime OAuth2 client must stay least-privilege for application use:
  `flags:read`, `flags:evaluate`, and `projects:read`.
- The admin OAuth2 client is only for the DCF admin dashboard flag-management
  flow and needs `flags:read`, `flags:write`, `flags:evaluate`, and
  `projects:read`.
- `INTELLITOGGLE_ADMIN_CLIENT_ID` and
  `INTELLITOGGLE_ADMIN_CLIENT_SECRET` are optional at process startup so the
  backend can deploy before the admin client exists. Read/evaluate operations
  can use the runtime OAuth2 client; bootstrap/update operations return `503`
  until the admin client values are present.
- The generated IntelliToggle bundle also includes `INTELLITOGGLE_TOKEN_URL`.
  Keep that value in the deployment runbook for direct curl smoke tests; the
  Dart OpenFeature provider derives the token route from `INTELLITOGGLE_API_URL`.
- Smoke test the client credentials with the IntelliToggle token and flag
  evaluation endpoints before restarting the DCF backend.
- Required runtime flag values for paid DCF plans are:
  - `limits.global.max_projects = -1`
  - `limits.project.max_functions = -1`
  - `limits.project.max_default_functions = 1`
  - `features.compute.can_deploy = true`
- Sandbox remains the restricted trial path and should not be treated as a paid
  production integration workspace.
- Enterprise contact-sales delivery is backend-owned. Store Brevo config in
  Secret Manager and do not expose the API key to the browser:
  - `ENTERPRISE_SUBMISSION_FORM`
  - `ENTERPRISE_SUBMISSION_RECIPIENT`
- Frontend submits enterprise inquiries to `POST /api/v1/enterprise/enterprise-signup`;
  the backend persists the lead in `application_data.public.enterprise_leads`
  and sends the Brevo notification server-side.
- When `CONTROL_PLANE_API_BASE_URL` and `CONTROL_PLANE_PRODUCT_LEAD_API_KEY`
  are configured, the backend also submits the inquiry to the Aortem control
  plane `POST /v1/product-enterprise-leads` endpoint. That control-plane lead
  is the canonical path for contract-led Enterprise review, RabbitSign,
  Mercury payment, and provisioning.
- Enterprise signup must not activate an Enterprise workspace or route the user
  into `/enterprise` by itself. Access is enabled only after the control-plane
  agreement and payment state is ready.
- Enterprise signup does not create, rename, or otherwise define the caller's
  canonical tenant/workspace. Frontends must still resolve tenant identity from
  auth bootstrap and `GET /api/v1/me/tenant`.
- Canonical enterprise payload fields are:
  - `first_name`
  - `last_name`
  - `email`
  - `organization`
  - `company_size`
  - `industry`
  - `use_case`
  - `timeline`
  - `message`
- The backend derives `full_name` internally from `first_name` and `last_name`
  before persisting the lead.

## Artifact Strategy

Preferred path:

1. Build zip artifact in frontend/build service.
2. Upload to GCS.
3. Pass `artifactUri` (`gs://bucket/path.zip`) in create request.

Runner artifact resolution:

1. Use `artifactUri` if provided:
   - `gs://...` via the connected GCP integration's access token
   - `http(s)://...` via `curl` (fallback `wget`)
   - local path copy
2. If no artifact URI, fallback zip build from `functions` table fields:
   - `code_file`
   - `docker_file`
   - `pubspec_yaml`

Important:

- `artifactBucket` and `artifactObjectPath` are currently metadata columns; download currently keys off `artifactUri`.
- Standardize a naming convention, for example:
  - `gs://dcf-artifacts/{projectId}/{functionId}/build-{timestamp}.zip`

## Provider Execution Semantics

`functions/deploy.sh` behavior:

- AWS path uploads zip to S3, starts CodeBuild, and waits for terminal build status.
- Azure path builds and pushes the image with `az acr build`, updates the target App Service container image, restarts the app, and verifies `linuxFxVersion`.
  - `appName` and ACR repository are treated separately.
  - The runner uses a sanitized lowercase repository for ACR builds and preserves the original Azure app name for the runtime target.
- GCP path builds and pushes the Docker image to Artifact Registry, then updates a target GKE deployment and waits for rollout status.

Therefore `succeeded` currently means:

- AWS/Azure/GCP build/deploy commands completed successfully in the runner process.
- For Azure specifically, the App Service image reference was updated successfully before the runner returned success.
- Some downstream platform rollout steps can still continue asynchronously (for example, Azure container pull/startup behavior after the restart).

## Azure Deployment Verification

For the current Azure App Service flow, verify a deployed function in this order:

1. Confirm the configured runtime image:

```bash
az webapp config show \
  --name <appName> \
  --resource-group <resourceGroup> \
  --query linuxFxVersion \
  -o tsv
```

Expected value:

```text
DOCKER|<acrLoginServer>/<repository>:latest
```

2. Confirm the Web App is reachable in Azure:

```bash
az webapp show \
  --name <appName> \
  --resource-group <resourceGroup> \
  --query "{state:state, defaultHostName:defaultHostName}" \
  -o json
```

3. Stream container logs:

```bash
az webapp log config \
  --name <appName> \
  --resource-group <resourceGroup> \
  --docker-container-logging filesystem

az webapp log tail \
  --name <appName> \
  --resource-group <resourceGroup>
```

4. Check the function endpoint directly:

```bash
curl https://<appName>.azurewebsites.net
```

Portal checks that should agree with the CLI:

- Overview -> Properties -> `Container Image`
- Log stream -> container startup logs
- Diagnose and solve problems / Instances -> pull/startup failures such as `ImageNotFoundFailure`

## GCP Runtime Deployment (Backend Service)

This backend itself is built and published to Artifact Registry with `cloudbuild.yaml`.

### 1) Build and Push Image

From repo root:

```bash
IMAGE="us-east1-docker.pkg.dev/<GCP_PROJECT>/<ARTIFACT_REPO>/dartcloudfunctions-backend:<TAG>"

gcloud builds submit dartcloudfunctions/backend \
  --config=dartcloudfunctions/backend/cloudbuild.yaml \
  --substitutions=_IMAGE="$IMAGE"
```

### 2) Roll Out to GKE

```bash
kubectl -n <NAMESPACE> set image deployment/<DEPLOYMENT_NAME> <CONTAINER_NAME>="$IMAGE"
kubectl -n <NAMESPACE> rollout status deployment/<DEPLOYMENT_NAME>
```

### 3) Verify Runner and API

```bash
kubectl -n <NAMESPACE> logs deployment/<DEPLOYMENT_NAME> --tail=200
```

Then call:

- `GET /api/v1/deploy/status`
- one test deployment create + status/events poll

## GCP Customer Function Deployment Contract

For customer function deployments, the GCP runner path in this repo performs:

1. building the function image
2. pushing that image to Artifact Registry
3. updating the selected runtime target

GCP deployments require an explicit runtime target. Cloud Run and GKE are
mutually exclusive choices in the frontend and API contract; the backend must
not silently fall back from one target to the other. GKE remains available as an
explicit advanced target for enterprise customers that provide an existing
cluster, namespace, deployment, and container name.

Current GCP function lifecycle in this repo:

- build source artifact is staged in GCS
- Cloud Build produces a Docker image
- image is pushed to Artifact Registry
- for `runtimeTarget=cloud_run`, runner executes `gcloud run deploy <serviceName> --image <image>`
- for `runtimeTarget=gke`, runner executes `kubectl set image deployment/<deploymentName> <containerName>=<image>`
- build webhook updates function status to `build_success` or `build_failed`
- deployment completion in the runner means the selected runtime accepted the
  new image update

GCP access-mode behavior:

- Function access is normalized to `public` or `private` from the saved function
  `trigger_type` / `access_management` values.
- Cloud Run deployments pass the normalized access mode to the runner.
  - `public` runs `gcloud run deploy ... --allow-unauthenticated`.
  - `private` runs `gcloud run deploy ... --no-allow-unauthenticated`.
- GKE deployments record the normalized access mode in deployment metadata and
  runner output, but the current GKE operation is only `kubectl set image`.
  Public/private enforcement for GKE must be configured in the customer's
  ingress, gateway, auth proxy, IAP, or equivalent runtime policy.

Required GCP target fields for all runner deployments:

- `projectId`
- `region`
- `artifactRepository`
- `runtimeTarget` (`cloud_run` or `gke`; required)

Required GCP target fields for Cloud Run:

- `serviceName`

Required GCP target fields for GKE:

- `namespace`
- `deploymentName`
- `containerName`

Optional GCP target fields:

- `rolloutTimeoutSeconds` (default `600`)

## Database Migrations Required (One-Time Per Environment)

This is not a per-deployment step.

- It is a one-time schema bootstrap for each database environment (dev/stage/prod).
- After it is applied once, frontend users do not need to trigger anything.
- The SQL is largely idempotent, so re-running it is generally safe.
- No SQL migration is required for the Cloud SQL proxy-only connectivity change; that rollout is runtime/configuration only.

Live verification snapshot from the `aortem-prod` SQL bastion on 2026-03-27:

- `dartcloudfunctions-prod.application_data` was missing `notification_settings`
- `dartcloudfunctions-prod.user_profiles` already had `notification_device_tokens`
  and `user_notifications`
- fresh `dartcloudfunctions-dev` was missing all notification tables

Follow-up verification on 2026-04-03:

- `dartcloudfunctions-prod.user_profiles.notification_device_tokens.tenant_id`
  is `character varying`
- `dartcloudfunctions-prod.user_profiles.user_notifications.tenant_id` is
  `character varying`
- `dartcloudfunctions-dev.user_profiles.notification_device_tokens.tenant_id`
  is `character varying`
- `dartcloudfunctions-dev.user_profiles.user_notifications.tenant_id` is
  `character varying`

Notification identity contract:

- `notification_device_tokens.id` remains `uuid`
- `user_notifications.id` remains `uuid`
- `notification_device_tokens.tenant_id` must be `character varying`
- `user_notifications.tenant_id` must be `character varying`
- `notification_device_tokens.user_id` stores the authenticated Firebase UID as `text`
- `notification_device_tokens.device_id` stores the client-supplied device identifier as `text`
- browser clients must not send an internal DB user UUID for push-token registration

The 2026-03-27 notification migrations are written to be idempotent so the same
files can be used for:

- prod catch-up on `application_data`
- fresh dev bootstrap for both databases
- re-runs without clobbering the existing prod `user_profiles` notification tables

Recommended rollout order for this repo:

1. Apply the full notification/bootstrap migration set in `dartcloudfunctions-dev`
   first.
2. Validate the notification settings page, inbox, and push-token registration
   flows against dev.
3. After dev looks good, apply the same idempotent SQL in `dartcloudfunctions-prod`.

Practical note from the live check on 2026-03-27:

- dev still needs the broader base bootstrap as well, not just notification
  tables
- prod already has the `user_profiles` notification tables, so its immediate
  gap is `application_data.notification_settings`

Apply in `application_data`:

- `internal-tooling/sql/2026-03-27_application_data_public_schema_bootstrap.sql`
- `internal-tooling/sql/2026-03-27_application_data_create_notification_settings.sql`
- `internal-tooling/sql/migrations/2026-05-23_application_data_create_ip_security_settings.sql`
- `internal-tooling/sql/2026-03-27_dev_public_schema_runtime_grants.sql`
- manually expand `enterprise_leads` with the additional enterprise contact
  fields (`first_name`, `last_name`, `industry`, `use_case`, `timeline`) and
  make `phone` nullable before deploying the updated enterprise signup API

Apply in `user_profiles`:

- `internal-tooling/sql/2026-03-27_user_profiles_public_schema_bootstrap.sql`
- `internal-tooling/sql/2026-03-27_user_profiles_create_notification_tables.sql`
- `internal-tooling/sql/migrations/2026-04-03_user_profiles_align_notification_tenant_ids_with_text_identity.sql`
- `internal-tooling/sql/2026-03-27_dev_public_schema_runtime_grants.sql`

Current note:

- the 2026-03-27 public schema bootstrap snapshots were generated from live prod
  and applied to `dartcloudfunctions-dev`
- the grants script is required because fresh dev objects were created by
  `postgres`, while the backend runs as `flux-gsa-dcf-dev@aortem-prod.iam`
- the 2026-04-03 tenant-id alignment migration has now been applied in both
  `dartcloudfunctions-dev.user_profiles` and
  `dartcloudfunctions-prod.user_profiles`

Apply for deployment runner tables (if not already applied):

- Ensure your deployment migration has already created `deployments` and
  `deployment_events` in `application_data`.

These migrations create/align:

- `tenants`
- `billing_webhook_events`
- `projects`
- `functions`
- `project_integrations`
- `enterprise_leads`
- `notification_settings`
- `users.tenant_id` (backfilled from `organization_id`)
- `users.organization_id` as a compatibility alias without an organizations FK
- `user_product_tours`
- `notification_device_tokens`
- `user_notifications`
- `deployments`
- `deployment_events`

Sandbox lifecycle notes:

- Sandbox trials run for 7 days from activation.
- Sandbox access ends at `sandbox_account.trialEndsAt`.
- Tenant and related data are purged at `sandbox_account.purgeAt`.
- The lifecycle worker sends reminder notifications and Brevo emails in the
  last 3, 2, and 1 day before `trialEndsAt`.
- During the grace window between `trialEndsAt` and `purgeAt`, billing and
  sandbox-status routes remain available so the tenant can still upgrade in
  place and retain data.
- After `purgeAt`, cleanup deletes tenant-owned application data, user-profile
  notification/device records, and Firebase Auth users for the tenant.

## Stripe Webhook Testing

Canonical webhook endpoints:

- dev sandbox/test mode: `https://dev-api.dartcloudfunctions.com/v1/webhooks/stripe`
- prod live mode: `https://api.dartcloudfunctions.com/v1/webhooks/stripe`

The backend accepts Stripe webhooks on the versioned path above. A legacy
`/webhooks/stripe` alias may exist in code for compatibility, but Stripe should
be configured to use `/v1/webhooks/stripe`.

Secret ownership:

- `STRIPE_WEBHOOK_SECRET` is resolved by the backend from Secret Manager
  for the active runtime project
- Helm should not hardcode this value
- dev must use the Stripe sandbox/test webhook signing secret
- prod must use the Stripe live webhook signing secret
- prod must use live-mode Stripe API keys and live-mode price IDs; test-mode
  keys or `price_` IDs will create sandbox Checkout Sessions even from
  `app.dartcloudfunctions.com`
- customer coupon codes are Stripe Promotion Codes entered directly in the
  Stripe-hosted Checkout page. The DartCloudFunctions app does not collect,
  validate, or pre-apply app coupon codes before redirect.
- paid plan changes for tenants with an existing Stripe subscription use a
  targeted Stripe Billing Portal `subscription_update_confirm` flow for the
  selected plan price. The matching Standard, Enhanced, and Enterprise prices
  must be enabled in the Stripe portal configuration under subscription update
  products; otherwise Stripe can reject the portal session.

How to verify dev sandbox delivery:

1. Ensure the Stripe sandbox destination is active and points to
   `https://dev-api.dartcloudfunctions.com/v1/webhooks/stripe`.
2. Trigger a real paid checkout from the DartCloudFunctions frontend against
   the dev API.
3. Complete the Stripe test-mode checkout.
4. Confirm webhook receipts were written in `application_data`.

Important distinction:

- a real app-driven checkout should populate tenant metadata and can update
  `subscription.externalId`
- a generic Stripe Dashboard/CLI test event only proves webhook delivery and
  signature validation; it will not map back to a tenant subscription unless
  the event contains DartCloudFunctions tenant metadata

Useful verification SQL in `application_data`:

```sql
SELECT count(*) AS webhook_events
FROM public.billing_webhook_events;
```

```sql
SELECT
  event_id,
  created_at
FROM public.billing_webhook_events
ORDER BY created_at DESC
LIMIT 10;
```

```sql
SELECT
  id,
  name,
  primary_email,
  subscription ->> 'plan' AS plan,
  subscription ->> 'status' AS status,
  subscription ->> 'externalId' AS stripe_subscription_id,
  stripe_customer_id,
  updated_at
FROM public.tenants
WHERE NULLIF(stripe_customer_id, '') IS NOT NULL
   OR NULLIF(subscription ->> 'externalId', '') IS NOT NULL
ORDER BY updated_at DESC;
```

Expected result after a successful paid dev checkout:

- `billing_webhook_events` row count increases
- the tenant keeps or gains a `stripe_customer_id`
- `subscription.status = 'active'`
- `subscription.externalId` contains a Stripe `sub_...` id for the paid tenant

Quick verification (run after applying SQL):

```sql
-- application_data
SELECT
  to_regclass('public.tenants') AS tenants_tbl,
  to_regclass('public.projects') AS projects_tbl,
  to_regclass('public.functions') AS functions_tbl,
  to_regclass('public.project_integrations') AS project_integrations_tbl,
  to_regclass('public.enterprise_leads') AS enterprise_leads_tbl,
  to_regclass('public.notification_settings') AS notification_settings_tbl;

-- user_profiles
SELECT
  to_regclass('public.user_product_tours') AS user_product_tours_tbl,
  to_regclass('public.notification_device_tokens') AS notification_device_tokens_tbl,
  to_regclass('public.user_notifications') AS user_notifications_tbl,
  EXISTS (
    SELECT 1
    FROM pg_constraint c
    JOIN pg_class t ON t.oid = c.conrelid
    JOIN pg_namespace n ON n.oid = t.relnamespace
    WHERE n.nspname = 'public'
      AND t.relname = 'users'
      AND c.conname = 'users_organization_id_fkey'
  ) AS users_organization_fk_present;
```

Expected result in `user_profiles`:

- `notification_settings_tbl` is not null in `application_data`
- `user_product_tours_tbl` is not null
- `notification_device_tokens_tbl` is not null
- `user_notifications_tbl` is not null
- `users_organization_fk_present = false`

Recommended ownership:

- Platform/DevOps or DBA applies this during environment provisioning/release.
- Do not leave this as a manual app-user action.

Recommended friction-free process:

1. Add this SQL execution to your infra release pipeline (or DB migration job).
2. Run it automatically before rolling out backend versions that use async deployment endpoints.
3. Keep it in source control as the canonical schema change record.

## Docker Image Requirements

Current backend Docker image includes runtime tooling needed by runner:

- `bash`
- `zip`, `unzip`
- `curl`, `wget`
- `awscli`
- `google-cloud-cli`
- Azure CLI (`az`)

`functions/deploy.sh` is made executable and symlinked to `/app/deploy.sh`.

## Legacy Synchronous Endpoints

Legacy synchronous deploy endpoints are disabled and return `410 Gone`:

- `POST /api/v1/deploy/aws`
- `POST /api/v1/deploy/azure`

Only use async project deployment endpoints:

- `POST /api/v1/projects/{projectId}/deployments`
- `GET /api/v1/projects/{projectId}/deployments/{deploymentId}`
- `GET /api/v1/projects/{projectId}/deployments/{deploymentId}/events`

## APIDog Sync Checklist

Update APIDog whenever contract changes, especially:

- `POST /projects/{projectId}/deployments` request fields (`target`, `auth`, `artifactFiles`, `artifactUri`).
- Keep the frontend rollout note current: draft save/update first, then async deployment with explicit artifacts.
- For Azure in `target`: `subscriptionId`, `resourceGroup`, `acrName`, `appName` or `containerAppName`, optional `repository`.
- For GCP in `target`: `projectId`, `region`, `artifactRepository`, `runtimeTarget`.
  - Cloud Run target: `serviceName`.
  - GKE target: `namespace`, `deploymentName`, `containerName`, optional `serviceName`.
  - Access mode is resolved from function `trigger_type` / `access_management`;
    Cloud Run enforces it through `--allow-unauthenticated` or
    `--no-allow-unauthenticated`.
- `GET /projects/{projectId}/deployments/{deploymentId}` response schema.
- `GET /projects/{projectId}/deployments/{deploymentId}/events` response schema.
- Admin feature flag contract changes in `backend/internal-tooling/apidog/dcf-admin-api.openapi.yaml`.
- status enum updates.
- Do not create an APIDog change for backend-only Cloud SQL connectivity updates unless an HTTP contract actually changes.

## Known Gaps

- GCP requires deployment target fields to be provided or resolvable from integration config. The GCP bucket config endpoint stores `region`, `artifactRepository`, explicit `runtimeTarget`, Cloud Run `serviceName` when fixed, and GKE `namespace`; deploy requests still provide the workload-specific `deploymentName` and `containerName` for GKE.
- GKE public/private enforcement is not controlled by the image rollout command.
  DCF records the intended access mode, but the customer's GKE ingress/auth
  layer must enforce it.
- End-to-end runtime health verification is not yet modeled as a separate post-deploy state/check.
