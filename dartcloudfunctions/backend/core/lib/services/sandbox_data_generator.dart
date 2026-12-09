// lib/modules/sandbox/services/sandbox_data_generator.dart
import 'dart:math';
import 'package:dartcloudfunctions_core/services/sandbox_fixtures.dart';
import 'package:faker_dart/faker_dart.dart'; //
import 'package:dartcloudfunctions_core/services/unique_id_generate_service.dart';

class SandboxDataGenerator {
  final Faker _faker = Faker.instance; //
  final Random _random;

  SandboxDataGenerator({int? seed}) : _random = Random(seed);

  /// Generate a list of realistic Projects
  List<Map<String, dynamic>> generateProjects({
    required String uid,
    required String organizationName,
    int count = 2,
  }) {
    final projects = <Map<String, dynamic>>[];

    for (int i = 0; i < count; i++) {
      // Use faker to generate a professional project name if fixtures run out
      final randomName = _faker.company
          .catchPhrase(); // e.g. "Proactive didactic contingency"
      final fixtureName = SandboxFixtures.getRandomProject(i);

      projects.add({
        'uid': uid,
        'organization_name': organizationName,
        // Mix fixtures with Faker for variety
        'project_name': i < 2 ? fixtureName : 'Project $randomName',
      });
    }
    return projects;
  }

  /// Generate Functions for a specific Project
  List<Map<String, dynamic>> generateFunctions({
    required String projectId,
    required String tenantId,
    required String lastChangeBy,
    int count = 3,
  }) {
    final functions = <Map<String, dynamic>>[];

    for (int i = 0; i < count; i++) {
      final template = SandboxFixtures.getRandomFunction(
        i + _random.nextInt(5),
      );
      final isDeployed = ['healthy', 'unhealthy'].contains(template['status']);

      // Generate a realistic fake description using Faker
      final description = _faker.lorem.sentence(); //

      functions.add({
        'id': generateSafeUniqueId(),
        'project_id': projectId,
        'tenant_id': tenantId,
        'name':
            '${template['name']}-${_faker.datatype.number(min: 100, max: 999)}', //
        'description': description,
        'last_change_by': lastChangeBy,
        'access_management': template['access'],
        'code_file': template['codeFile'],
        'pubspec_yaml':
            'name: ${template['name']}\ndependencies:\n  shelf: ^1.4.2',
        'docker_file': 'FROM google/dart-runtime',
        'status': template['status'],
        'endpoint': isDeployed
            ? 'https://${template['name']}-${_faker.internet.domainName()}.dartcloudfunctions.net' //
            : null,
        'created_at': DateTime.now()
            .subtract(Duration(days: _random.nextInt(30)))
            .toIso8601String(),
        'updated_at': DateTime.now().toIso8601String(),
      });
    }
    return functions;
  }
}
