<p align="center">
  <img align="center" alt="DartCloudFunctions" src="dartcloudfunctions/admin/assets/icons/DCFColored.svg" />
</p>

<h2 align="center">DartCloudFunctions</h2>

<!-- x-hide-in-docs-end -->
<p align="center" class="github-badges">
  <a href="https://github.com/dartcloudfunctions/dartcloudfunctions/tags">
    <img alt="Release" src="https://img.shields.io/static/v1?label=release&message=v0.0.1-pre+13&color=blue&style=for-the-badge" />
  </a>
  <br/>
  <a href="https://dart.dev/">
    <img alt="Built with Dart" src="https://img.shields.io/badge/built%20with-Dart-0175C2?style=for-the-badge" />
  </a>
  <a href="https://firebase.google.com/">
    <img alt="Auth" src="https://img.shields.io/badge/auth-Firebase-FFCA28?style=for-the-badge" />
  </a>
  <a href="https://stripe.com/">
    <img alt="Billing" src="https://img.shields.io/badge/billing-Stripe-635BFF?style=for-the-badge" />
  </a>
  <br/>
  <a href="https://github.com/dartcloudfunctions/dartcloudfunctions">
    <img alt="Deploy Targets" src="https://img.shields.io/badge/deploy-GCP%20%7C%20Azure%20%7C%20AWS-0F172A?style=for-the-badge" />
  </a>
</p>
<!-- x-hide-in-docs-start -->

# DartCloudFunctions

This repository contains the open-source DartCloudFunctions platform: a cloud-agnostic system for creating, managing, and deploying Dart functions across multiple cloud providers from a single control plane. It includes the customer-facing frontend, the admin app, and the Dart backend that handles authentication, tenant bootstrap, billing, project and function management, cloud integrations, and deployment orchestration.

## The Workflow

- A user signs in from the frontend using Firebase Authentication.
- The backend verifies the Firebase ID token and bootstraps the authenticated user into a canonical tenant/workspace.
- The user creates projects and Dart functions within that tenant context.
- The platform stores function metadata, project state, and deployment context in the backend control plane.
- The user connects GCP, Azure, or AWS through the integration flow. AWS uses OIDC-based access with S3 artifacts, CodeBuild, ECR, and Lambda container deployments.
- Deployment requests are queued and executed through the backend runner so the same platform can target different cloud environments without changing the core authoring experience.
- Tenant subscription and billing state determine feature access, limits, sandbox eligibility, and paid-plan capabilities.

## Admin Control Plane

- The admin frontend is hosted at `https://manage-ops.dartcloudfunctions.com`.
- The admin API is hosted separately at `https://admin.dartcloudfunctions.com`.
- The active backend server entrypoint is `dartcloudfunctions/backend/api/bin/server.dart`.
- That single backend runtime dispatches between the admin and public HTTP surfaces.
- Route composition lives in `dartcloudfunctions/backend/api/lib/route/route.dart`:
  - `AdminApiRoutes` serves `/auth/*` and `/api/v1/admin/*`
  - `UserApiRoutes` serves the public `/api/v1/*` product APIs
- Admin sign-in stays on Firebase / Identity Platform in the frontend, then the backend verifies the Firebase ID token server-side through the existing Firebase Admin SDK path.
- The admin frontend should send the Firebase ID token to `POST /auth/sso` on the admin API and then use `Authorization: Bearer <idToken>` for protected admin routes.

Access model:

- Only users in the configured admin domain are eligible to enter the admin app.
- Eligible users in that domain are auto-provisioned as `viewer`.
- `viewer` access is read-only inside the admin dashboard.
- Elevated roles are `admin` and `super_user`; `super_user` is restricted by `ADMIN_SUPER_USER_EMAILS`.
- The bootstrap `super_user` allowlist is controlled by `ADMIN_SUPER_USER_EMAILS`.
- Admin dashboard invitations are sent through `/api/v1/admin/invitations` on the admin API.
- Admin invitations are stored in the canonical `user_invitations` table with the admin invitation scope; the old `admin_invitations` table remains removed.
- Backend-generated admin invitation emails require `ADMIN_APP_BASE_URL=https://manage-ops.dartcloudfunctions.com`.

API documentation:

- Main product API spec: `dartcloudfunctions/backend/internal-tooling/apidog/dartcloudfunctions.openapi.yaml`
- Dedicated admin API spec for APIDog import: `dartcloudfunctions/backend/internal-tooling/apidog/dcf-admin-api.openapi.yaml`

Admin feature flags:

- DartCloudFunctions runtime flags are controlled through the admin dashboard Feature Flags page.
- The admin API manages those flags through IntelliToggle OAuth2/API calls, not direct database edits.
- Read-only admin viewers can inspect and evaluate flags.
- Elevated admins can bootstrap missing DCF-owned flags and update defaults/enabled state.
- The DCF-owned flag catalog is currently `limits.global.max_projects`, `limits.project.max_functions`, `limits.project.max_default_functions`, and `features.compute.can_deploy`.

Current pre-release function upload contract:

- `POST /api/v1/functions/upload/code`
- `POST /api/v1/functions/upload/docker`
- `POST /api/v1/functions/upload/yaml`
- These endpoints are `multipart/form-data` only.
- The file field name is `file`.
- `projectId` is required as a multipart text field.
- Azure uploads require the configured Azure identity to have `Storage Blob Data Contributor` on the target storage account or container. Without that data-plane role, the upload APIs return `403` with Azure `AuthorizationPermissionMismatch`.
- The canonical contract lives in `dartcloudfunctions/backend/internal-tooling/apidog/dartcloudfunctions.openapi.yaml`.

## GCP Workload Identity

- GCP Workload Identity Federation is customer-scoped, not platform-global.
- `POST /api/v1/projects/{projectId}/integrations/gcp/wif/connect`, `POST /api/v1/projects/{projectId}/integrations/gcp/wif/verify`, and `POST /api/v1/projects/{projectId}/integrations/gcp/wif/diagnostics` require:
  - `gcpProjectId`
  - `serviceAccountEmail`
  - `workloadIdentityProjectNumber`
  - `workloadIdentityPool`
  - `workloadIdentityProvider`
- Before calling those endpoints, the customer must already have:
  - a dedicated Google service account in their own GCP account/project
  - a customer-owned workload identity pool/provider that trusts the DCF runtime identity
- These values must come from the customer's GCP account because the customer project decides which external Kubernetes identity it trusts.
- `gcpProjectId` is the customer target project where DCF deploys or validates resources.
- `serviceAccountEmail` is the customer-created target service account DCF will impersonate.
- `workloadIdentityProjectNumber` is the numeric host project for the workload identity pool and provider and may differ from `gcpProjectId`.
- `connect` stores the onboarding contract only. It does not create the customer service account, workload identity pool, or workload identity provider in GCP.
- Customer bootstrap is a one-time setup per customer project/environment. Do not repeat it for every function deployment or release unless the customer changes project, service account, or workload identity pool/provider.
- After `connect`, the operator must run the returned `gcloud iam service-accounts add-iam-policy-binding ... --role="roles/iam.workloadIdentityUser"` command on the customer-owned target service account before calling `verify`.
- Apply that grant on the target service account's own IAM policy (`IAM & Admin -> Service Accounts -> <target service account> -> Permissions`). A project-level IAM grant on the target service account principal does not satisfy DCF impersonation verification.
- `diagnostics` runs the same backend auth chain as `verify` and returns step-by-step results for: projected Kubernetes token load, STS exchange, IAMCredentials access-token minting, project access, optional bucket access, and optional bucket listing.
- The optional bucket-list diagnostic is debug-only. It requires broader `storage.buckets.list` permission than the normal product flow.
- The backend persists the normalized WIF target on the integration row and reuses it for verification, GCS artifact access, and GCP deploy/undeploy flows.
- The public API rejects `workloadIdentityAudience`, `workloadIdentityProviderResource`, and full provider resource shortcuts. Send the split-field provider shape only.
- Do not rely on a single backend-wide `GCP_STS_AUDIENCE` or `GCP_WI_*` env var for multi-tenant customer onboarding.
- The legacy `POST /api/v1/projects/{projectId}/integrations/gcp` key-upload flow is disabled.
- Stored GCP service-account JSON keys, ADC fallback, and ambient `gcloud` fallback are not used for customer GCP integrations.
- The current customer onboarding model grants `roles/iam.workloadIdentityUser` on the customer-owned service account to a federated `principal://iam.googleapis.com/.../subject/...` member derived from the customer's workload identity pool.
- Do not use the older direct service-account binding pattern of granting `roles/iam.serviceAccountTokenCreator` or `roles/iam.serviceAccountUser` to `serviceAccount:flux-gsa-dcf-dev@your-organization-prod.iam.gserviceaccount.com` for this onboarding flow.
- Minimum validated customer-side prerequisites:
  - workload identity pool is `ACTIVE`
  - workload identity provider is `ACTIVE`
  - provider attribute mapping includes `google.subject=assertion.sub`
  - provider `issuerUri` and `allowedAudiences` match the DCF runtime issuer for the target environment
  - the customer service account grants `roles/iam.workloadIdentityUser` to the matching federated `principal://...` member
  - `iam.googleapis.com`, `iamcredentials.googleapis.com`, and `sts.googleapis.com` are enabled in the customer project
- Example customer values:
  - `gcpProjectId=your-gcp-project`
  - `serviceAccountEmail=dcf-dev-1@your-gcp-project.iam.gserviceaccount.com`
  - `workloadIdentityProjectNumber=123456789012`
  - `workloadIdentityPool=dcf-gke-pool`
  - `workloadIdentityProvider=dcf-gke-provider`
- Recommended standardization for customer onboarding:
  - reuse `workloadIdentityPool=dcf-gke-pool`
  - reuse `workloadIdentityProvider=dcf-gke-provider`
  - recommend customer service-account IDs following `dcf-<environment>-1`
  - treat `gcpProjectId`, `serviceAccountEmail`, and `workloadIdentityProjectNumber` as the values that normally vary per customer
- Canonical customer walkthrough: [dartcloudfunctions/docs/components/dartcloudfunctions/modules/ROOT/pages/gcp-customer-workload-identity.adoc](dartcloudfunctions/docs/components/dartcloudfunctions/modules/ROOT/pages/gcp-customer-workload-identity.adoc)
- Backend runbook details: [dartcloudfunctions/backend/README.md](dartcloudfunctions/backend/README.md)

## Using JWT tokenization for the time being

- Protected APIs currently use Firebase ID tokens sent as `Authorization: Bearer <idToken>`.
- The backend derives the authenticated `tenant_id` from the verified token bootstrap path and uses that as the canonical workspace identity for the cloud-agnostic control plane.
- This token-based approach currently secures the frontend and backend coordination layer while the platform is still pre-release.
- Additional OAuth 2.0 and SSO improvements may still evolve before production launch.
- Reference note: https://feedback.featurebase.app/p/support-oauth-20-flow-for-sso

## Abandoned Carts

- Stripe-hosted Checkout is used for paid subscription flows tied to platform plans.
- Billing is a supporting capability in this repository, not the primary product surface; the core product is the cloud-agnostic Dart functions platform.
- Abandoned-cart recovery is optional and can be enabled through Stripe-supported flows if the product team decides to use it.
- Reference: https://docs.stripe.com/payments/checkout/abandoned-carts?payment-ui=stripe-hosted

## Current Plan Policy

- Sandbox remains the short-lived trial tier with its existing restrictions.
- Standard, Enhanced, and Enterprise currently allow unlimited tenant-scoped projects.
- Standard, Enhanced, and Enterprise currently allow unlimited functions per project.
- Standard customers remain restricted to GCP-only cloud connectivity and deployment targets.
- Enhanced and Enterprise use the broader multi-cloud product surface.

## Contributing

We welcome contributions that improve the Dart Cloud Functions platform, including backend APIs, frontend flows, deployment logic, multi-cloud integration behavior, tests, and documentation. If you want to contribute, start with [CONTRIBUTING.md](CONTRIBUTING.md). Pull requests should stay aligned with the current tenant-based architecture, Firebase-authenticated API flow, and the platform behavior documented in the backend runbook.

## Support

For support related to this repository, use GitHub issues and discussions. When reporting issues, include the affected app area, target cloud, environment, reproduction steps, and any relevant API responses or deployment logs.

## Licensing

This repository is licensed under the Apache License, Version 2.0. See [LICENSE](LICENSE) for the full text.

Contributions are submitted under the same license and must include a `Signed-off-by` line (Developer Certificate of Origin). See [CONTRIBUTING.md](CONTRIBUTING.md) for the contribution workflow.

## Enhance with DartCloudFunctions

This codebase supports the full DartCloudFunctions experience: a unified platform for building and deploying Dart functions across cloud providers with a shared control plane for auth, tenant management, integrations, billing, and deployment automation. Use the frontend, admin, and backend modules together for the most accurate view of how the platform works.
