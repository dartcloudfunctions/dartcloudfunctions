# Frontend

This app is built as a static Nuxt site for Firebase Hosting.

## Local development

Use Node 24, Java 21 and the Firebase CLI (tested with 15.5.0). Run these commands from the frontend directory.

```sh
npm ci
npm run test:firebase
npm run test:emulators
```

The last command starts temporary Auth and Storage emulators, checks an upload, read and deletion, tests denied access and shuts both down. It uses synthetic data. No Google sign-in, cloud project, paid storage or service-account file is required.

For an interactive session set `NUXT_PUBLIC_API_BASE_URL=http://127.0.0.1:8080` in the ignored local `.env`, adjusting the port for your **local** API. Leave deployment URLs unset or point them to loopback. Run `npm run firebase:local` in one terminal and `npm run dev` in another. Open `http://127.0.0.1:5000`. Use a fresh browser profile with fictional accounts. Stop both commands with Ctrl+C.

Local builds select `demo-dartcloudfunctions` and connect to 127.0.0.1 on ports 9099 (Auth) and 9199 (Storage). Only an authenticated user can access files in `users/<their UID>/<filename>` in the demo bucket. Never deploy the emulator rules. Push and Suite authentication are disabled locally. An unavailable emulator causes local requests to fail. The API needs its own local configuration to verify emulator tokens. Never enable emulator tokens on hosted servers.

## Hosted builds

Set `NUXT_PUBLIC_API_BASE_URL` and the `NUXT_PUBLIC_FIREBASE_` web settings before generating static files. Supply API_KEY, PROJECT_ID, AUTH_DOMAIN and APP_ID. Include STORAGE_BUCKET when needed, plus MESSAGING_SENDER_ID and VAPID_KEY for web push. Only Firebase Web SDK client settings belong in public variables. Never use privileged credentials.

The production project is restricted to its exact application origin. Each preview needs separate non-production settings. The build prerenders the public messaging configuration for the production worker. Verify the deployed origin and configuration before enabling notifications.

Use `npm run generate` to produce the static site after setting the environment. Do not reuse a production build as a local environment.

## AWS OIDC Frontend E2E

The AWS integration flow has a dedicated Cypress spec:

```powershell
$env:NUXT_PUBLIC_API_BASE_URL = 'http://localhost:3000'
npm run build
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

This mocked test covers the frontend contract only. Use a separate, authorized test environment for provider checks.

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

## Hosted checkout

The public API disables checkout by default. The Firebase emulators do not simulate Stripe. Use a separate authorized test deployment for the optional hosted integration.
