// function_domain_service.dart
import 'package:dartcloudfunctions_core/entities/function_domain.dart';
import 'package:dartcloudfunctions_core/repository.dart';

class FunctionDomainService {
  final FunctionDomainRepository repository;

  FunctionDomainService(this.repository);

  Future<List<FunctionDomain>> getDomainsForUser(String userId) =>
      repository.getByUserId(userId);
}
