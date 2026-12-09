import 'package:dartcloudfunctions_api/modules/sandbox/sandbox_service.dart';
import 'package:dartcloudfunctions_core/entities/function.dart';
import 'package:dartcloudfunctions_core/entities/project.dart';
import 'package:dartcloudfunctions_core/entities/tenant.dart';
import 'package:dartcloudfunctions_core/repository.dart';
import 'package:dartcloudfunctions_core/value_objects/billing_cycle.dart';
import 'package:dartcloudfunctions_core/value_objects/subscription_status.dart';
import 'package:dartcloudfunctions_core/value_objects/subscription_tier.dart';
import 'package:dartcloudfunctions_core/value_objects/tenant_subscription.dart';
import 'package:dartcloudfunctions_infra/persistence/sand_box_repositiry_impl.dart';
import 'package:test/test.dart';

void main() {
  test(
    'activateSandboxForUser rejects tenants with an active paid subscription',
    () async {
      final tenant = Tenant(
        id: 'tenant_paid',
        name: 'Paid Tenant',
        primaryEmail: 'owner@example.com',
        ownerId: 'user_123',
        subscription: TenantSubscription(
          plan: SubscriptionTier.standard,
          status: SubscriptionStatus.active,
          billingCycle: BillingCycle.annual,
          startDate: DateTime.utc(2026, 1, 1),
        ),
        isActive: true,
        isSandbox: false,
        createdAt: DateTime.utc(2026, 1, 1),
        updatedAt: DateTime.utc(2026, 1, 1),
      );

      final tenantRepo = _FakeTenantRepository(tenant);
      final seeder = _TrackingSandboxSeeder();
      final service = SandboxService(tenantRepo, seeder);

      await expectLater(
        service.activateSandboxForUser(
          tenantId: 'tenant_paid',
          uid: 'user_123',
        ),
        throwsA(isA<SandboxActivationConflict>()),
      );

      expect(tenantRepo.updateCalled, isFalse);
      expect(seeder.resetCalled, isFalse);
    },
  );

  test(
    'activateSandboxForUser sets purge metadata for the sandbox tenant',
    () async {
      final tenant = Tenant(
        id: 'tenant_free',
        name: 'Free Tenant',
        primaryEmail: 'owner@example.com',
        ownerId: 'user_123',
        subscription: null,
        isActive: true,
        isSandbox: false,
        createdAt: DateTime.utc(2026, 1, 1),
        updatedAt: DateTime.utc(2026, 1, 1),
      );

      final tenantRepo = _FakeTenantRepository(tenant);
      final seeder = _TrackingSandboxSeeder();
      final service = SandboxService(tenantRepo, seeder);

      final result = await service.activateSandboxForUser(
        tenantId: 'tenant_free',
        uid: 'user_123',
      );

      expect(tenantRepo.updateCalled, isTrue);
      expect(tenantRepo.updatedTenant, isNotNull);
      expect(tenantRepo.updatedTenant!.sandboxAccount, isNotNull);
      expect(
        tenantRepo.updatedTenant!.sandboxAccount!.purgeAt,
        tenantRepo.updatedTenant!.sandboxAccount!.trialEndsAt.add(
          const Duration(days: 3),
        ),
      );
      expect(
        tenantRepo.updatedTenant!.sandboxAccount!.reminderDaysSent,
        isEmpty,
      );
      expect(result['purgeGraceDays'], 3);
      expect(seeder.resetCalled, isTrue);
    },
  );

  test(
    'sandbox reset explicitly confirms integration cleanup and stops on a blocked delete',
    () async {
      final projectRepo = _ResetProjectRepository();
      final seeder = SandboxSeeder(
        projectRepo: projectRepo,
        functionRepo: _EmptyFunctionRepository(),
      );

      await expectLater(
        seeder.resetSandboxData(
          tenantId: 'tenant-123',
          uid: 'user-123',
          organizationName: 'Sandbox Org',
        ),
        throwsA(isA<StateError>()),
      );

      expect(projectRepo.confirmIntegrationRemoval, isTrue);
    },
  );
}

class _FakeTenantRepository implements TenantRepository {
  Tenant? tenant;
  bool updateCalled = false;
  Tenant? updatedTenant;

  _FakeTenantRepository(this.tenant);

  @override
  Future<Tenant?> getTenantByOwnerId(String ownerId) async => tenant;

  @override
  Future<Tenant?> getTenantById(String id) async => tenant;

  @override
  Future<Tenant> updateTenant(String id, Map<String, dynamic> updates) async {
    updateCalled = true;
    final merged = {...?tenant?.toMap(), ...updates};
    updatedTenant = Tenant.fromMap(merged);
    tenant = updatedTenant;
    return updatedTenant!;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    throw UnimplementedError(
      'Unexpected TenantRepository call: ${invocation.memberName}',
    );
  }
}

class _TrackingSandboxSeeder extends SandboxSeeder {
  bool resetCalled = false;

  _TrackingSandboxSeeder()
    : super(
        projectRepo: _NoopProjectRepository(),
        functionRepo: _NoopFunctionRepository(),
      );

  @override
  Future<void> resetSandboxData({
    required String tenantId,
    required String uid,
    required String organizationName,
  }) async {
    resetCalled = true;
  }
}

class _NoopProjectRepository implements ProjectRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) {
    throw UnimplementedError(
      'Unexpected ProjectRepository call: ${invocation.memberName}',
    );
  }
}

class _NoopFunctionRepository implements FunctionRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) {
    throw UnimplementedError(
      'Unexpected FunctionRepository call: ${invocation.memberName}',
    );
  }
}

class _ResetProjectRepository implements ProjectRepository {
  bool? confirmIntegrationRemoval;

  @override
  Future<List<ProjectModel>> listProjects(String tenantId) async => [
    ProjectModel(
      id: 'project-123',
      organizationName: 'Sandbox Org',
      projectName: 'Sandbox Project',
      isDefault: true,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    ),
  ];

  @override
  Future<ProjectDeletionResult> deleteProject({
    required String tenantId,
    required String projectId,
    bool confirmIntegrationRemoval = false,
  }) async {
    this.confirmIntegrationRemoval = confirmIntegrationRemoval;
    return const ProjectDeletionResult(
      outcome: ProjectDeletionOutcome.integrationConfirmationRequired,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    throw UnimplementedError(
      'Unexpected ProjectRepository call: ${invocation.memberName}',
    );
  }
}

class _EmptyFunctionRepository implements FunctionRepository {
  @override
  Future<List<FunctionModel>> listByTenant(String tenantId) async => [];

  @override
  dynamic noSuchMethod(Invocation invocation) {
    throw UnimplementedError(
      'Unexpected FunctionRepository call: ${invocation.memberName}',
    );
  }
}
