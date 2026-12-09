# Changelog

## [0.0.3]
### Added
* Enabled AWS provider deployment setup for the hosted DartCloudFunctions flow.
* Added AWS OIDC setup, storage validation, and CodeBuild-backed Lambda container deployment guidance.
* Added browser-facing AWS OIDC E2E coverage and provider entitlement coverage.

### Changed
* Hardened subscription and route-guard behavior so protected product routes depend on active subscription state.
* Updated provider setup flows so AWS, Azure, and GCP configuration states are handled more consistently.
* Refreshed backend and frontend runbooks for current hosted development and QA workflows.

### Fixed
* Fixed AWS account ID parsing during OIDC verification.
* Persisted QA tenant organization data needed for real-user provider testing.
* Removed stale GCP/Azure assumptions from provider configuration paths where the selected provider is AWS.
* Fixed OAuth2 Applications client listing and creation by moving the client credentials table into an idempotent database migration with runtime grants.

### Notes
This release prepares DartCloudFunctions `0.0.3` for promotion from `development` to `main`. Apply `backend/internal-tooling/sql/migrations/2026-06-29_application_data_create_oauth2_clients.sql` to the `application_data` database before validating OAuth2 Applications management.

## [0.0.2]
### Added
* Added admin invitation and operator access-management updates for the hosted admin experience.
* Added feature-flag management improvements in the admin surface.
* Added DartCodeAI access entry points and workspace QA session bootstrap coverage.

### Changed
* Tightened production-domain route protection and internal redirect handling for frontend flows.
* Refined enterprise lead, plan, billing, and provider-facing UI flows for the current hosted product contract.
* Removed placeholder connected-device rows from password and settings screens until real device-session data is available.

### Fixed
* Improved Stripe subscription reconciliation and billing portal fallback handling.
* Standardized enterprise lead routing through the control plane.
* Aligned Azure storage verification and protected-resource flows with the current provider setup.

### Notes
This release prepares DartCloudFunctions `0.0.2` for promotion from `development` to `main`. No data migrations are required.

## [0.0.1]
- Initial pre-release version of the DartCloudFunctions App.
- Refresh GitLab CI pipeline routing with scoped validation, E2E, release triggers, and manual helm publishing.
- Add Firebase hosting support for admin/docs with updated scripts and preview referrer management.
- Update repo ignore rules and build/hosting scripts for Nuxt output handling and GTM env support.
