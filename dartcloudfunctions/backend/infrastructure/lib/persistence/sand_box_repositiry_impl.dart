// lib/modules/sandbox/seeders/sandbox_seeder.dart
import 'dart:async';
import 'package:dartcloudfunctions_core/services/sandbox_data_generator.dart';
import 'package:ds_standard_features/ds_standard_features.dart' as LOGGING;
import 'package:dartcloudfunctions_core/repository.dart';
import 'package:dartcloudfunctions_core/entities/function.dart';
import 'package:dartcloudfunctions_core/entities/project.dart';

class SandboxSeeder {
  final LOGGING.Logger _logger = LOGGING.Logger('SandboxSeeder');
  final ProjectRepository _projectRepo;
  final FunctionRepository _functionRepo;
  final SandboxDataGenerator _generator;

  SandboxSeeder({
    required ProjectRepository projectRepo,
    required FunctionRepository functionRepo,
  }) : _projectRepo = projectRepo,
       _functionRepo = functionRepo,
       _generator = SandboxDataGenerator();

  /// ✅ FIXED: Seeds exactly 1 project with 1 function
  Future<void> seedSandboxData({
    required String tenantId,
    required String uid,
    required String organizationName,
  }) async {
    try {
      _logger.info(
        '🌱 Seeding sandbox data for Tenant: $tenantId, Org: $organizationName',
      );

      // ✅ Create ONLY 1 demo project
      final projectsData = _generator.generateProjects(
        uid: uid,
        organizationName: organizationName,
        count: 1, // ✅ FIXED: Only 1 project
      );

      for (final pData in projectsData) {
        // Create Project in DB
        final project = await _projectRepo.createProject(
          tenantId: tenantId,
          uid: pData['uid'],
          projectName: pData['project_name'],
          organizationName: pData['organization_name'],
        );

        // ✅ Create ONLY 1 function for this project
        final functionsData = _generator.generateFunctions(
          projectId: project.id,
          tenantId: tenantId,
          lastChangeBy: uid,
          count: 1, // ✅ FIXED: Only 1 function
        );

        for (final fData in functionsData) {
          final fn = FunctionModel.fromJson(fData);
          await _functionRepo.create(fn);
        }

        _logger.info('✅ Sandbox seeded: 1 project (${project.id}), 1 function');
      }

      _logger.info('✅ Sandbox seeding complete.');
    } catch (e) {
      _logger.severe('❌ Error seeding sandbox data: $e');
      rethrow;
    }
  }

  /// ✅ FIXED: Reset by deleting EVERYTHING (projects + functions)
  /// Then re-seed from scratch
  Future<void> resetSandboxData({
    required String tenantId,
    required String uid,
    required String organizationName,
  }) async {
    _logger.info('🔄 Resetting sandbox data...');

    try {
      // 1️⃣ Delete all functions for this tenant
      final existingFunctions = await _functionRepo.listByTenant(tenantId);
      for (final fn in existingFunctions) {
        await _functionRepo.delete(fn.id);
      }
      _logger.info('🗑️ Deleted ${existingFunctions.length} functions');

      // 2️⃣ Delete all projects for this tenant
      final existingProjects = await _projectRepo.listProjects(tenantId);
      for (final proj in existingProjects) {
        final deletion = await _projectRepo.deleteProject(
          tenantId: tenantId,
          projectId: proj.id,
          confirmIntegrationRemoval: true,
        );
        if (deletion.outcome != ProjectDeletionOutcome.deleted) {
          throw StateError(
            'Sandbox reset could not delete project ${proj.id}: '
            '${deletion.outcome.name}',
          );
        }
      }
      _logger.info('🗑️ Deleted ${existingProjects.length} projects');

      // 3️⃣ Re-seed from scratch (1 project, 1 function)
      await seedSandboxData(
        tenantId: tenantId,
        uid: uid,
        organizationName: organizationName,
      );

      _logger.info('✅ Sandbox reset complete');
    } catch (e) {
      _logger.severe('❌ Error resetting sandbox: $e');
      rethrow;
    }
  }
}
