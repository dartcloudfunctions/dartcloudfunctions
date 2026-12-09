import 'package:dartcloudfunctions_core/entities/alert_type.dart';
import 'package:dartcloudfunctions_core/entities/dart_runtime_version.dart';
import 'package:dartcloudfunctions_core/entities/export_settings.dart';
import 'package:dartcloudfunctions_core/entities/function.dart';
import 'package:dartcloudfunctions_core/entities/function_domain.dart';
import 'package:dartcloudfunctions_core/entities/integration.dart';
import 'package:dartcloudfunctions_core/entities/ip_security_model.dart';
import 'package:dartcloudfunctions_core/entities/notification_model.dart';
import 'package:dartcloudfunctions_core/entities/pricing_tier.dart';
import 'package:dartcloudfunctions_core/entities/project.dart';
import 'package:dartcloudfunctions_core/entities/tenant.dart';
import 'package:dartcloudfunctions_core/entities/trigger_type.dart';
import 'package:dartcloudfunctions_core/value_objects/billing_cycle.dart';
import 'package:dartcloudfunctions_core/value_objects/subscription_status.dart';
import 'package:dartcloudfunctions_core/value_objects/subscription_tier.dart';

import 'entities/user.dart';

/// Abstract repository interfaces for domain entities.
abstract class AuthRepository {
  Future<String> authenticate(String email, String password);
}

abstract class UserRepository {
  Future<List<UserModel>> listUsers(String tenantId);
  Future<UserModel?> getUser(String id);
}

abstract class DartRuntimeRepository {
  Future<List<DartRuntimeVersion>> getAll();
}

abstract class TriggerTypeRepository {
  Future<List<TriggerType>> getAll();
}

abstract class AlertTypeRepository {
  Future<List<AlertType>> getAll();
}

abstract class FunctionDomainRepository {
  Future<List<FunctionDomain>> getByUserId(String userId);
}

/// ✅ New Pricing Tier Repository Interface
abstract class PricingTireRepository {
  /// Get all pricing tiers
  Future<List<PricingTierModel>> getAllTiers();
}

// FILE: lib/core/repositories/tenant_repository.dart
// FILE: lib/core/repositories/tenant_repository.dart
/// Repository contract for tenant CRUD + billing integration.
abstract class TenantRepository {
  // ---------- CRUD ----------
  Future<Tenant> createTenant(Tenant tenant);
  Future<Tenant?> getTenantById(String id);
  Future<List<Tenant>> listTenants();
  Future<Tenant> updateTenant(String id, Map<String, dynamic> updates);
  Future<void> deleteTenant(String id);
  Future<Tenant?> getTenantByOwnerId(String ownerId); // ✅ New method
  /// Convenience: read a user's current subscription (e.g., by owner/user id).
  Future<Map<String, dynamic>> getUserSubscriptionStatus(String userId);

  // ---------- Sandbox ----------
  Future<List<String>> findExpiredSandboxTenantIds();
  Future<List<String>> getUserUidsByTenant(String tenantId);
  Future<void> deleteTenantAndUsers(String tenantId);

  // ---------- Billing: subscriptions ----------
  /// Upsert the complete subscription document (plan/status/cycle/ids/trial).
  Future<Tenant> updateSubscription({
    required String tenantId,
    required SubscriptionTier plan,
    required SubscriptionStatus status,
    required BillingCycle billingCycle,
    String? externalId, // e.g., Stripe subscription id (sub_...)
    DateTime? trialEndDate,
    DateTime? canceledAt,
  });

  /// Update only the subscription status (e.g., active/past_due/canceled).
  Future<void> updateSubscriptionStatus({
    required String tenantId,
    required SubscriptionStatus status,
  });

  // ---------- Billing: Stripe customer linkage ----------
  /// Save or update Stripe customer linkage for this tenant.
  Future<void> updateStripeCustomerId({
    required String tenantId,
    required String customerId, // cus_...
    String? customerName,
  });

  /// Resolve a tenant by its persisted Stripe customer identifier.
  Future<Tenant?> getTenantByStripeCustomerId(String customerId);

  // ---------- Optional: webhook idempotency ----------
  /// Return true if a Stripe webhook event id was already processed.
  Future<bool> isWebhookProcessed(String eventId);

  /// Mark a Stripe webhook event id as processed (idempotency).
  Future<void> markWebhookProcessed(String eventId);

  // ---------- GCS Integration ----------
  /// Update the tenant's linked GCS bucket name.
  /// This is called when the customer links their own bucket from the frontend.
  Future<void> updateGcsBucketName({
    required String tenantId,
    required String bucketName,
  });

  // ...existing methods...

  Future<String?> getLinkedBucketName(String tenantId);
}

/// -------------Project Repo -----------------------///
/// ------------- Project Repo ----------------------- ///
// repository.dart
abstract class ProjectRepository {
  Future<ProjectModel> createProject({
    required String tenantId,
    required String uid,
    required String projectName,
    required String organizationName,
  });

  Future<List<ProjectModel>> listProjects(String tenantId);

  Future<void> setDefaultProject({
    required String tenantId,
    required String projectId,
  });

  Future<ProjectModel?> getDefaultProject(String tenantId);

  Future<int> getProjectsCount(String tenantId);
  Future<ProjectDeletionResult> deleteProject({
    required String tenantId,
    required String projectId,
    bool confirmIntegrationRemoval = false,
  });
}

abstract class FunctionRepository {
  Future<FunctionModel> create(FunctionModel fn);
  Future<FunctionModel> save(FunctionModel fn);
  Future<FunctionModel> update(FunctionModel fn);
  Future<List<FunctionModel>> listByProject(String projectId);
  Future<List<FunctionModel>> listByTenant(String tenantId);
  Future<void> updateStatus(String fnId, String status);
  Future<void> updateStatusAndEndpoint(
    String fnId,
    String status,
    String? endpoint,
  );
  Future<void> updateEndpoint(String fnId, String endpoint);
  Future<List<FunctionModel>> listDeployedFunctions(String projectId);
  Future<List<FunctionModel>> listNonDraftFunctions(String projectId);
  Future<List<FunctionModel>> listDefaultFunctions({
    required String tenantId,
    required String projectId,
  });
  Future<FunctionModel> setDefaultFunction({
    required String tenantId,
    required String functionId,
    required int maxDefaults,
  });
  Future<Map<String, dynamic>> getFunctionsSummary(String projectId);
  Future<FunctionModel?> getById(String functionId);
  Future<bool> delete(String functionId);
}

/// Abstract repository interface
abstract class IntegrationRepository {
  /// Create a new cloud integration record for a project
  Future<Integration> createIntegration(Integration integration);

  /// Get all integrations for a specific project
  Future<List<Integration>> getIntegrationsByProject(String projectId);
  Future<Integration> updateIntegration(Integration integration);
}

abstract class ExportRepository {
  // Changed parameter from userId to tenantId
  Future<List<int>> generateExportFile(
    ExportSettings settings,
    String tenantId,
  );
}

abstract class IpSecurityRepository {
  Future<IpSecuritySettings> getSettings(String tenantId);

  // ✅ FIXED: Removed 'String userId' to match your implementation
  Future<void> updateSettings(String tenantId, IpSecuritySettings settings);
}

abstract class NotificationRepository {
  Future<NotificationSettings> getSettings(String tenantId);
  Future<void> updateSettings(String tenantId, NotificationSettings settings);
  Future<void> upsertDeviceToken(NotificationDeviceToken token);
  Future<List<NotificationDeviceToken>> listDeviceTokens({
    required String tenantId,
    required String userId,
  });
  Future<void> deactivateDeviceToken({
    required String tenantId,
    required String userId,
    required String deviceId,
  });
  Future<String?> getUserEmail(String userId);
  Future<void> createInAppNotification(InAppNotification notification);
  Future<InAppNotificationPage> listInAppNotifications({
    required String tenantId,
    required String userId,
    int limit = 20,
    bool unreadOnly = false,
  });
  Future<void> markNotificationRead({
    required String tenantId,
    required String userId,
    required String notificationId,
  });
  Future<void> markAllNotificationsRead({
    required String tenantId,
    required String userId,
  });
  Future<String?> getLatestDeploymentRequesterUid({
    required String tenantId,
    required String functionId,
  });
}

/// Abstract interface for Product Tour Repository
abstract class IProductTourRepository {
  /// Checks if the main tour is completed (Returns true/false)
  Future<bool> getTourStatus(String userId);

  /// Sets the tour status (True for completed, False for not)
  Future<void> setTourStatus(String userId, bool completed);

  /// Deletes the tour record (Resets status to uncompleted)
  Future<void> deleteTourStatus(String userId);
}
