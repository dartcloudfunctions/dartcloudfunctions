# DartCloudFunctions suite setup

The default-off `POST /internal/aortem-suite/provision` route accepts only the
configured Google workload identity and a bounded canonical Standard contract.
Customer Firebase tokens and client-supplied tenant or role headers cannot
provision a workspace. Identity verification uses the exact audience, numeric
subject and service-account email with fixed Google signing keys.

One transaction in `application_data` creates the dedicated tenant, one native
project, two environment names and immutable suite membership/application
mappings. Stable organization/application IDs and an advisory transaction lock
make retries converge. Different input, a suspended tenant, an altered project
or missing environment fails rather than overwriting an existing workspace.
Existing contact emails never select an account. Technical contact addresses
use the reserved `.invalid` domain; this route sends no email.

Setup does not create Stripe customers, cloud projects, buckets, builds, provider
credentials or paid capacity. Cloud execution remains in the customer's own
connected account. Membership roles are limited to owner/admin/viewer, with
billing, support and other non-product roles mapped to viewer.

Apply `infrastructure/sql/20260928_suite_provisioning.sql` through the normal
schema-owner path after backup and review. Runtime setup requires SELECT/INSERT
on the new tables and the two native tables only. No migration runs on startup.
Each setup invocation owns a connection with five-second connect/query deadlines
and shorter transaction statement/lock waits. The handler admits at most one
setup operation at a time and limits the input to 64 KiB.

Configuration remains disabled by default. Enabling it requires
`AORTEM_SUITE_SETUP_ENABLED=true`, `AORTEM_SUITE_SETUP_AUDIENCE`,
`AORTEM_SUITE_WORKER_SUBJECT`, `AORTEM_SUITE_WORKER_EMAIL` and
`AORTEM_SUITE_FIREBASE_PROJECT`.

## Customer access

The separately gated `GET /api/suite/session` verifies the suite Firebase token,
fresh canonical membership and the matching local subject, revision, native
project and both environments. The effective role is the intersection of the
canonical and local roles. It returns workspace identifiers without issuing a
standalone login or using email to attach an account. Revocation, suspended or
damaged workspaces, redirects, oversized authority responses and outages deny
access. One in-flight lookup per process limits database use; excess requests
receive a retryable response.

`AORTEM_SUITE_ACCESS_ENABLED=true` also requires the fixed HTTPS
`AORTEM_SUITE_API_BASE_URL` and `AORTEM_SUITE_FIREBASE_PROJECT`. Access is off by
default. Requests carrying `X-Aortem-Organization` cannot enter standalone
resource or billing handlers. The session itself does not enable cloud changes.

Before enablement, complete secure frontend handoff,
application/environment isolation, the 100 monthly management-operation limit,
shared storage/egress/cost controls and actual owner-account first use. A setup
receipt alone grants no customer access. The existing shared $5/month additional
usage allowance and existing-capacity restriction remain unchanged.
