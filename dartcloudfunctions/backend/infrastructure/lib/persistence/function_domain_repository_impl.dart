import 'package:postgres/postgres.dart';
import 'package:dartcloudfunctions_core/entities/function_domain.dart';
import 'package:dartcloudfunctions_core/repository.dart';

class FunctionDomainRepositoryImpl implements FunctionDomainRepository {
  final Connection db;

  FunctionDomainRepositoryImpl(this.db);

  @override
  Future<List<FunctionDomain>> getByUserId(String userId) async {
    final result = await db.execute(
      Sql.named('SELECT * FROM function_domains WHERE user_id = @userId'),
      parameters: {'userId': userId},
    );

    return result.map((row) {
      final map = row.toColumnMap(); // safely access by column names
      return FunctionDomain(
        id: map['id'] as String,
        functionId: map['function_id'] as String,
        userId: map['user_id'] as String,
        domainUrl: map['domain_url'] as String,
        createdAt: map['created_at'] as DateTime,
        updatedAt: map['updated_at'] as DateTime,
      );
    }).toList();
  }
}
