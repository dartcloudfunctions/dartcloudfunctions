import 'dart:io';

import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:dartcloudfunctions_api/modules/suite/suite_session_handler.dart';
import 'package:dartcloudfunctions_api/server.dart';
import 'package:dcf_hosted_integrations/billing_routes.dart';
import 'package:dcf_hosted_integrations/suite_function_handler.dart';
import 'package:platform_suite_runtime/platform_suite_runtime.dart';
import 'package:postgres/postgres.dart';
import 'package:shelf/shelf.dart';

Future<void> main() => runServer(
  loadBilling: (pool, config) async {
    final billing = await BillingRoutes.create(pool, config);
    return (api: billing.router.call, webhooks: billing.webhookRouter.call);
  },
  loadSuiteOperations: _suiteOperations,
);

Handler _suiteOperations(PostgresPool dbPool, ResolveSuitePrincipal? resolve) {
  SuiteResourceExecutor? suiteOperations;
  if (resolve != null &&
      Platform.environment['AORTEM_SUITE_OPERATIONS_ENABLED'] == 'true') {
    final authority = Uri.parse(
      Platform.environment['AORTEM_SUITE_RESOURCE_AUTHORITY'] ?? '',
    );
    final identity = SuiteResourceWorkloadIdentity(authority);
    suiteOperations = SuiteResourceExecutor(
      PostgresSuiteResourceJournal(
        dbPool.openSuiteConnection,
        product: SuiteRuntimeProduct.dartcloudfunctions,
        measureStoredBytes: (tx, scope) async =>
            (await tx.execute(
                  Sql.named(
                    'SELECT coalesce(sum(octet_length(to_jsonb(f)::text)),0)::bigint FROM functions f WHERE tenant_id=@tenant',
                  ),
                  parameters: {'tenant': scope.tenantId},
                )).single.single
                as int,
      ),
      SuiteResourceClient(
        authority: authority,
        product: SuiteRuntimeProduct.dartcloudfunctions,
        workloadToken: identity.token,
      ),
    );
  }
  return suiteFunctionHandler(resolve: resolve, executor: suiteOperations);
}
