import 'dart:convert';

import 'package:ds_shelf/ds_shelf.dart';

Middleware errorMiddleware() {
  return (Handler innerHandler) {
    return (Request req) async {
      try {
        return await innerHandler(req);
      } catch (e, st) {
        print('🔥 Unhandled error: $e\n$st');
        return Response.internalServerError(
          body: jsonEncode({'error': e.toString()}),
          headers: {'Content-Type': 'application/json'},
        );
      }
    };
  };
}
