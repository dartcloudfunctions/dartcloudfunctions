// function_domain_controller.dart
import 'dart:convert';

import 'package:dartcloudfunctions_core/services/function_domain_service.dart';
import 'package:ds_shelf/ds_shelf.dart';

class FunctionDomainController {
  final FunctionDomainService service;

  FunctionDomainController(this.service);

  Future<Response> getFunctionDomainFromGCloud(
    Request request,
    String userId,
  ) async {
    final domains = await service.getDomainsForUser(userId);
    final response = domains
        .map(
          (d) => {
            'id': d.id,
            'functionId': d.functionId,
            'domainUrl': d.domainUrl,
          },
        )
        .toList();
    return Response.ok(
      jsonEncode(response),
      headers: {'Content-Type': 'application/json'},
    );
  }

  Router get router {
    final router = Router();
    router.get('/<userId>', getFunctionDomainFromGCloud);
    return router;
  }
}
