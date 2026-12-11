# Hosted integrations

This entrypoint adds Stripe checkout, signed webhooks, and metered Suite operations to the same DartCloudFunctions server used by the public build. It is for operators who have the private package source. The commercial deployment keeps its own release process.

1. Place a reviewed checkout of the private `platform-billing` repository alongside the DartCloudFunctions repository. The required package directories are listed in this package's pubspec. Use a revision in which the billing core resolves the Stripe module from its sibling directory.
2. From this directory run `dart pub get`, then `dart compile kernel bin/server.dart` for a local build check. Run `dart test test/referral_policy_test.dart` for referral behavior. The Suite operation tests require the disposable PostgreSQL instance and test variables described in the tests.
3. Configure the server's Stripe keys, webhook signing secret and price IDs before running this entrypoint. Suite operations also require the configured metering authority and verified identity settings. The server keeps existing tenant, signature and admission checks.

The public entrypoint in `../../backend/api/bin` can be built independently.
