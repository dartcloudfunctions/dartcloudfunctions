import 'dart:convert';

import 'package:dartcloudfunctions_api/route/users_route.dart';
import 'package:ds_shelf/ds_shelf.dart';
import 'package:test/test.dart';

void main() {
  group('managed user role route', () {
    test('resolves the documented mounted path', () async {
      final userRouter = Router();
      registerManagedUserRoleRoute(userRouter, (Request req, String targetUid) {
        return Future.value(
          Response.ok(
            jsonEncode(<String, String>{'uid': targetUid}),
            headers: const <String, String>{
              'Content-Type': 'application/json',
            },
          ),
        );
      });

      final rootRouter = Router()..mount('/api/v1', userRouter.call);
      final response = await rootRouter(
        Request(
          'PUT',
          Uri.parse('https://example.com/api/v1/users/test-user/role'),
        ),
      );

      expect(response.statusCode, 200);
      expect(await response.readAsString(), '{"uid":"test-user"}');
    });

    test('does not expose the old broken mounted path', () async {
      final userRouter = Router();
      registerManagedUserRoleRoute(userRouter, (Request req, String targetUid) {
        return Future.value(Response.ok(targetUid));
      });

      final rootRouter = Router()..mount('/api/v1', userRouter.call);
      final response = await rootRouter(
        Request('PUT', Uri.parse('https://example.com/api/v1/test-user/role')),
      );

      expect(response.statusCode, 404);
    });
  });
}
