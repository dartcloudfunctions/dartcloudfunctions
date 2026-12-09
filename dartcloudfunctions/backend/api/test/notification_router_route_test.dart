import 'dart:convert';

import 'package:dartcloudfunctions_api/config/app_config.dart';
import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:dartcloudfunctions_api/route/notification_router.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import 'package:test/test.dart';

void main() {
  test('mounted push-token route reaches notification handler', () async {
    final config = AppConfiguration.forTesting();
    final pool = PostgresPool(config: config);
    final router = Router()
      ..mount(
        '/api/setting/notification',
        NotificationRouter.create(pool, config).router,
      );

    final response = await router(
      Request(
        'POST',
        Uri.parse('http://localhost/api/setting/notification/push-tokens'),
        body: jsonEncode({'device_id': '', 'token': ''}),
        context: {
          'user': {'tenant_id': 'tenant-1', 'uid': 'user-1'},
        },
      ),
    );

    expect(response.statusCode, 400);
    expect(await response.readAsString(), contains('device_id and token'));
  });
}
