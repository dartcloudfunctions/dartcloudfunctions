# Frontend

This app is built as a static Nuxt site for Firebase Hosting.

## Setup

```bash
npm install
```

## Required Public Runtime Config

The frontend no longer hardcodes the backend API host.

You must provide:

```bash
NUXT_PUBLIC_API_BASE_URL=https://dev-api.dartcloudfunctions.com
```

AI access is licensed through DartCodeAI's public contract:

```bash
NUXT_PUBLIC_DARTCODEAI_API_BASE_URL=https://dev-api.dartcodeai.com
NUXT_PUBLIC_DARTCODEAI_APP_URL=https://app.dartcodeai.com
```

or for prod:

```bash
NUXT_PUBLIC_API_BASE_URL=https://api.dartcloudfunctions.com
NUXT_PUBLIC_DARTCODEAI_API_BASE_URL=https://api.dartcodeai.com
NUXT_PUBLIC_DARTCODEAI_APP_URL=https://app.dartcodeai.com
```

This value is read from `runtimeConfig.public.apiBaseUrl` and is baked into the static build output.

Product-side AI entry points must consume DartCodeAI's public access contract
instead of DartCodeAI internals: call
`GET /api/v1/billing/access?productKey=dartcloudfunctions` and honor
`aiFeatureAccess.visible` and `aiFeatureAccess.enabled`.

Firebase auth is now initialized from the active Firebase Hosting origin at runtime:

```bash
https://app.dartcloudfunctions.com/__/firebase/init.json
```

No Firebase web keys need to be injected through GitLab variables or hardcoded in the frontend source.
The browser loads `__/firebase/init.json` from the current Hosting origin and uses that payload to initialize Firebase Auth.

## Local Development

```bash
NUXT_PUBLIC_API_BASE_URL=https://dev-api.dartcloudfunctions.com npm run dev
```

## Production Build

```bash
NUXT_PUBLIC_API_BASE_URL=https://api.dartcloudfunctions.com npm run build
```

## CI/CD

The Firebase Hosting pipeline maps GitLab variables into `NUXT_PUBLIC_API_BASE_URL`:

- preview/non-main builds use `BACKEND_PUBLIC_API_BASE_URL_DEV`
- main deploys use `BACKEND_PUBLIC_API_BASE_URL_PROD`

Provider deployment submissions use `NUXT_PUBLIC_DEPLOYMENT_API_BASE_URL`.
For feature-branch Firebase previews, normal app traffic can use the branch
preview API while real AWS/Azure/GCP deployment lifecycle calls use the stable
dev backend from `BACKEND_PUBLIC_API_BASE_URL_DEV`. Preview backends deliberately
return `DEPLOYMENT_SUBMISSIONS_DISABLED` because external cloud identities trust
stable dev/prod workload subjects, not ephemeral preview namespace subjects.

The same pipeline maps DartCodeAI access checks to `dev-api.dartcodeai.com` for
preview/non-main builds and `api.dartcodeai.com` for main deploys unless
`DARTCODEAI_PUBLIC_API_BASE_URL_DEV` or `DARTCODEAI_PUBLIC_API_BASE_URL_PROD`
override those defaults.

## AWS OIDC Frontend E2E

The AWS integration flow has a dedicated Cypress spec:

```powershell
NUXT_PUBLIC_API_BASE_URL=http://localhost:3000 npm run build
$env:NITRO_HOST = '0.0.0.0'
$env:NITRO_PORT = '3000'
npm run preview
```

In a second shell:

```powershell
$env:CYPRESS_BASE_URL = 'http://localhost:3000'
npm run cypress:run -- --browser firefox --spec cypress/e2e/aws-oidc.cy.js
```

The spec uses mocked backend responses to prove the frontend contract:

- AWS card is visible.
- CLI setup commands are fetched and displayed.
- role ARN and region are submitted to `/integrations/aws/oidc/verify`.
- S3 bucket validation calls `/integrations/aws/bucket/validate`.
- bucket and CodeBuild configuration save calls `/integrations/aws/bucket/save`.
- refreshed UI reloads connected storage state.

This Cypress test is necessary but not enough for release evidence. For GitLab
tickets that change AWS OIDC behavior, also run the live browser QA flow from
the backend AWS OIDC runbook: Firefox QA profile, `/qa-login` as
`workspaceagent@aortem.io`, real QA AWS role verification, real S3 validate and
save, then refresh persistence.

## Tenant Context

Frontend tenant resolution is backend-owned for every plan: `standard`,
`enhanced`, and `enterprise`.

- Read the authenticated tenant from `GET /api/v1/me/tenant`.
- Treat the returned tenant as the canonical organization/workspace identity.
- Do not ask the user to type an organization name to discover their tenant.
- Do not treat the enterprise contact form organization/company field as tenant
  identity. That form submits a sales lead only.
- `organization_name`, `current_organization`, and similar localStorage values
  are compatibility/display cache only. They may mirror the tenant name for
  existing components, but they are not the source of truth.

Project creation and project selection flows should always derive tenant context
from the authenticated backend session, then pass the tenant name only as a
display/compatibility field where legacy APIs still expect `organization_name`.

## Stripe Sandbox Testing

Use the dev frontend against the dev API:

```bash
NUXT_PUBLIC_API_BASE_URL=https://dev-api.dartcloudfunctions.com npm run dev
```

Current webhook endpoints:

- dev sandbox/test mode: `https://dev-api.dartcloudfunctions.com/v1/webhooks/stripe`
- prod live mode: `https://api.dartcloudfunctions.com/v1/webhooks/stripe`

Important notes for frontend testing:

- Use a real DartCloudFunctions checkout flow for a paid plan if you want to verify tenant subscription persistence.
- A generic Stripe Dashboard or Stripe CLI test event only proves webhook delivery/signature validation.
- Generic test events do not include DartCloudFunctions tenant metadata, so they will not populate `subscription.externalId` for a tenant.

Recommended dev verification flow:

1. Start the frontend with `NUXT_PUBLIC_API_BASE_URL=https://dev-api.dartcloudfunctions.com`.
2. Trigger checkout from the app for a non-sandbox paid plan.
3. Complete the Stripe test-mode checkout.
4. Confirm the dev sandbox webhook destination is active in Stripe and points to `https://dev-api.dartcloudfunctions.com/v1/webhooks/stripe`.
5. Verify the backend wrote the webhook receipt and tenant subscription fields.

Expected backend result after a successful paid dev checkout:

- `application_data.public.billing_webhook_events` gets new rows
- `public.tenants.subscription->>'status' = 'active'`
- `public.tenants.subscription->>'externalId'` contains a Stripe `sub_...` id

Useful SQL in `application_data`:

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
