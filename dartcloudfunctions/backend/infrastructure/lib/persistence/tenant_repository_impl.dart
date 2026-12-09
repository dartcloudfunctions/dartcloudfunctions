import 'dart:convert';

import 'package:dartcloudfunctions_api/config/app_config.dart';
import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:dartcloudfunctions_core/entities/tenant.dart';
import 'package:dartcloudfunctions_core/repository.dart';
import 'package:dartcloudfunctions_core/services/unique_id_generate_service.dart';
import 'package:dartcloudfunctions_core/value_objects/billing_cycle.dart';
import 'package:dartcloudfunctions_core/value_objects/subscription_status.dart';
import 'package:dartcloudfunctions_core/value_objects/subscription_tier.dart';
import 'package:postgres/postgres.dart';

class TenantRepositoryImpl implements TenantRepository {
  final PostgresPool _pool;

  TenantRepositoryImpl(AppConfiguration config)
    : _pool = PostgresPool.shared(config);

  TenantRepositoryImpl.withPool(PostgresPool pool) : _pool = pool;

  Future<Connection> _conn() async => _pool.getAppConnection();

  // ===== util =====

  // Your safe unique id generator (inlined so it â€œjust worksâ€)

  String _normalizePlan(String plan) {
    return SubscriptionTierX.fromString(plan).name;
  }

  Map<String, dynamic> _defaultSubscriptionDoc({
    required String plan, // sandbox|standard|enhanced|enterprise
    String billingCycle = 'annual', // or 'monthly'
    String status = 'active',
    String? externalId,
    DateTime? trialEndDate,
    DateTime? canceledAt,
    DateTime? startDate,
    DateTime? endDate,
  }) {
    return {
      'plan': plan,
      'status': status,
      'billingCycle': billingCycle,
      'startDate': (startDate ?? DateTime.now().toUtc())
          .toUtc()
          .toIso8601String(),
      'endDate': endDate?.toUtc().toIso8601String(),
      'trialEndDate': trialEndDate?.toUtc().toIso8601String(),
      'canceledAt': canceledAt?.toUtc().toIso8601String(),
      'externalId': externalId,
    };
  }

  // ===== CRUD =====

  @override
  Future<Tenant> createTenant(Tenant tenant) async {
    final conn = await _conn();

    // honor provided id; generate if empty
    final id = (tenant.id).isEmpty ? generateSafeUniqueId() : tenant.id;

    final subscriptionJson = jsonEncode(tenant.subscription?.toJson());
    final sandboxJson = tenant.sandboxAccount != null
        ? jsonEncode(tenant.sandboxAccount!.toJson())
        : null;

    final rs = await conn.execute(
      Sql.named('''
        INSERT INTO public.tenants (
          id, name, primary_email, contact_name, owner_id,
          is_active, is_sandbox,
          subscription, sandbox_account,
          stripe_customer_id, stripe_customer_name
        )
        VALUES (
          @id, @name, @email, @contact, @owner,
          @active, @is_sandbox,
          @subscription::jsonb, @sandbox::jsonb,
          @stripe_id, @stripe_name
        )
        RETURNING
          id, name, primary_email, contact_name, owner_id,
          is_active, is_sandbox,
          subscription, sandbox_account,
          created_at, updated_at,
          stripe_customer_id, stripe_customer_name
      '''),
      parameters: {
        'id': id,
        'name': tenant.name,
        'email': tenant.primaryEmail,
        'contact': tenant.contactName,
        'owner': tenant.ownerId,
        'active': tenant.isActive,
        'is_sandbox': tenant.isSandbox,
        'subscription': subscriptionJson,
        'sandbox': sandboxJson,
        'stripe_id': tenant.stripeCustomerId,
        'stripe_name': tenant.stripeCustomerName,
      },
    );

    return Tenant.fromMap(rs.first.toColumnMap().cast<String, dynamic>());
  }

  @override
  Future<Tenant?> getTenantById(String id) async {
    final conn = await _conn();
    final rs = await conn.execute(
      Sql.named('''
        SELECT
          id, name, primary_email, contact_name, owner_id,
          is_active, is_sandbox,
          subscription, sandbox_account,
          created_at, updated_at,
          stripe_customer_id, stripe_customer_name
        FROM public.tenants
        WHERE id = @id
        LIMIT 1
      '''),
      parameters: {'id': id},
    );
    if (rs.isEmpty) return null;
    return Tenant.fromMap(rs.first.toColumnMap().cast<String, dynamic>());
  }

  @override
  Future<List<Tenant>> listTenants() async {
    final conn = await _conn();
    final rs = await conn.execute(
      Sql.named('''
      SELECT
        id, name, primary_email, contact_name, owner_id,
        is_active, is_sandbox,
        subscription, sandbox_account,
        created_at, updated_at,
        stripe_customer_id, stripe_customer_name
      FROM public.tenants
      ORDER BY created_at DESC
    '''),
      parameters: const {},
    );
    return rs
        .map((r) => Tenant.fromMap(r.toColumnMap().cast<String, dynamic>()))
        .toList();
  }

  @override
  Future<Tenant> updateTenant(String id, Map<String, dynamic> updates) async {
    // allowlist fields
    final allowed = <String, dynamic>{};
    void pick(String k) {
      if (updates.containsKey(k)) allowed[k] = updates[k];
    }

    for (final k in [
      'name',
      'primary_email',
      'contact_name',
      'is_active',
      'is_sandbox',
      'subscription',
      'sandbox_account',
      'stripe_customer_id',
      'stripe_customer_name',
    ]) {
      pick(k);
    }

    if (allowed.isEmpty) {
      final t = await getTenantById(id);
      if (t == null) {
        throw StateError('Tenant not found: $id');
      }
      return t;
    }

    final sets = <String>[];
    final params = <String, dynamic>{'id': id};

    allowed.forEach((k, v) {
      final paramKey = 'p_$k';
      if (k == 'subscription' || k == 'sandbox_account') {
        sets.add('$k = @$paramKey::jsonb');
        params[paramKey] = jsonEncode(v);
      } else {
        sets.add('$k = @$paramKey');
        params[paramKey] = v;
      }
    });
    sets.add('updated_at = now()');

    final conn = await _conn();
    final rs = await conn.execute(
      Sql.named('''
        UPDATE public.tenants
        SET ${sets.join(', ')}
        WHERE id = @id
        RETURNING
          id, name, primary_email, contact_name, owner_id,
          is_active, is_sandbox,
          subscription, sandbox_account,
          created_at, updated_at,
          stripe_customer_id, stripe_customer_name
      '''),
      parameters: params,
    );

    if (rs.isEmpty) throw StateError('Tenant not found: $id');
    return Tenant.fromMap(rs.first.toColumnMap().cast<String, dynamic>());
  }

  @override
  Future<void> deleteTenant(String id) async {
    final conn = await _conn();
    await conn.execute(
      Sql.named('DELETE FROM public.tenants WHERE id=@id'),
      parameters: {'id': id},
    );
  }

  // ===== Subscription helpers =====

  /// Called by UI to show current subscription; returns a DUMMY response
  /// if the user has no tenant yet (so "no package selected" doesnâ€™t break UX).
  @override
  Future<Map<String, dynamic>> getUserSubscriptionStatus(String userId) async {
    final conn = await _conn();
    final rs = await conn.execute(
      Sql.named('''
        SELECT subscription
        FROM public.tenants
        WHERE owner_id = @owner
        ORDER BY created_at DESC
        LIMIT 1
      '''),
      parameters: {'owner': userId},
    );

    if (rs.isEmpty) {
      // Dummy response (no tenant / no package selected yet)
      return {
        'plan': 'none', // explicitly "no package"
        'status': 'inactive',
        'billingCycle': 'annual',
        'trialEndDate': null,
        'externalId': null,
        'message':
            'No tenant found for this user; returning default subscription.',
      };
    }

    final sub = rs.first.toColumnMap()['subscription'];
    if (sub is Map<String, dynamic>) return sub;
    if (sub is String) return jsonDecode(sub) as Map<String, dynamic>;
    return {
      'plan': 'none',
      'status': 'inactive',
      'billingCycle': 'annual',
      'trialEndDate': null,
      'externalId': null,
    };
  }

  // ===== Billing / Stripe integration =====

  @override
  Future<Tenant> updateSubscription({
    required String tenantId,
    required SubscriptionTier plan,
    required SubscriptionStatus status,
    required BillingCycle billingCycle,
    String? externalId,
    DateTime? trialEndDate,
    DateTime? canceledAt,
  }) async {
    final existingTenant = await getTenantById(tenantId);
    if (existingTenant == null) {
      throw StateError('Tenant not found: $tenantId');
    }

    final existingSubscription = existingTenant.subscription;
    final subscriptionDoc = <String, dynamic>{
      'plan': plan.name,
      'status': status.name,
      'billingCycle': billingCycle.name,
      'startDate': (existingSubscription?.startDate ?? DateTime.now().toUtc())
          .toUtc()
          .toIso8601String(),
      'endDate': existingSubscription?.endDate?.toUtc().toIso8601String(),
      'trialEndDate': trialEndDate?.toUtc().toIso8601String(),
      'canceledAt': (canceledAt ?? existingSubscription?.canceledAt)
          ?.toUtc()
          .toIso8601String(),
      'externalId': externalId,
    };

    final conn = await _conn();
    final isSandbox = plan == SubscriptionTier.sandbox;
    final rs = await conn.execute(
      Sql.named('''
        UPDATE public.tenants SET
          subscription = @subscription::jsonb,
          is_sandbox = @isSandbox,
          sandbox_account = CASE WHEN @isSandbox THEN sandbox_account ELSE NULL END,
          updated_at = now()
        WHERE id = @id
        RETURNING
          id, name, primary_email, contact_name, owner_id,
          is_active, is_sandbox,
          subscription, sandbox_account,
          created_at, updated_at,
          stripe_customer_id, stripe_customer_name
      '''),
      parameters: {
        'id': tenantId,
        'subscription': jsonEncode(subscriptionDoc),
        'isSandbox': isSandbox,
      },
    );

    if (rs.isEmpty) throw StateError('Tenant not found: $tenantId');
    return Tenant.fromMap(rs.first.toColumnMap().cast<String, dynamic>());
  }

  @override
  Future<void> updateSubscriptionStatus({
    required String tenantId,
    required SubscriptionStatus status,
  }) async {
    final conn = await _conn();
    await conn.execute(
      Sql.named('''
        UPDATE public.tenants
        SET subscription = jsonb_set(
              subscription::jsonb, '{status}', to_jsonb(@status::text), true
            ),
            updated_at = now()
        WHERE id = @id
      '''),
      parameters: {'id': tenantId, 'status': status.name},
    );
  }

  @override
  Future<void> updateStripeCustomerId({
    required String tenantId,
    required String customerId,
    String? customerName,
  }) async {
    final conn = await _conn();
    await conn.execute(
      Sql.named('''
        UPDATE public.tenants
        SET stripe_customer_id   = @cid,
            stripe_customer_name = COALESCE(@cname, stripe_customer_name),
            updated_at           = now()
        WHERE id = @id
      '''),
      parameters: {'id': tenantId, 'cid': customerId, 'cname': customerName},
    );
  }

  @override
  Future<Tenant?> getTenantByStripeCustomerId(String customerId) async {
    final conn = await _conn();
    final rs = await conn.execute(
      Sql.named('''
        SELECT
          id, name, primary_email, contact_name, owner_id,
          is_active, is_sandbox,
          subscription, sandbox_account,
          created_at, updated_at,
          stripe_customer_id, stripe_customer_name
        FROM public.tenants
        WHERE stripe_customer_id = @customerId
        LIMIT 1
      '''),
      parameters: {'customerId': customerId},
    );

    if (rs.isEmpty) return null;
    return Tenant.fromMap(rs.first.toColumnMap().cast<String, dynamic>());
  }

  // ===== Convenience: create tenant directly from a package selection =====
  // Call this when a user picks a plan during signup/checkout.
  Future<Tenant> createTenantForSubscription({
    required String ownerId,
    required String name,
    required String primaryEmail,
    String? contactName,
    required String plan, // sandbox|standard|enhanced|enterprise
    String billingCycle = 'annual', // or 'monthly'
    String? stripeCustomerId,
    String? stripeCustomerName,
  }) async {
    final conn = await _conn();

    final normalizedPlan = _normalizePlan(plan);
    final isSandbox = normalizedPlan == 'sandbox';
    final id = generateSafeUniqueId();

    final subscriptionDoc = _defaultSubscriptionDoc(
      plan: normalizedPlan,
      billingCycle: billingCycle,
      status: 'active',
    );

    final rs = await conn.execute(
      Sql.named('''
        INSERT INTO public.tenants (
          id, name, primary_email, contact_name, owner_id,
          is_active, is_sandbox,
          subscription, sandbox_account,
          stripe_customer_id, stripe_customer_name
        )
        VALUES (
          @id, @name, @email, @contact, @owner,
          TRUE, @is_sandbox,
          @subscription::jsonb, NULL,
          @stripe_id, @stripe_name
        )
        RETURNING
          id, name, primary_email, contact_name, owner_id,
          is_active, is_sandbox,
          subscription, sandbox_account,
          created_at, updated_at,
          stripe_customer_id, stripe_customer_name
      '''),
      parameters: {
        'id': id,
        'name': name,
        'email': primaryEmail,
        'contact': contactName,
        'owner': ownerId,
        'is_sandbox': isSandbox,
        'subscription': jsonEncode(subscriptionDoc),
        'stripe_id': stripeCustomerId,
        'stripe_name': stripeCustomerName,
      },
    );

    return Tenant.fromMap(rs.first.toColumnMap().cast<String, dynamic>());
  }
  // --- ADD THESE TO TenantRepositoryImpl ---

  @override
  Future<bool> isWebhookProcessed(String eventId) async {
    final conn = await _conn();

    // Checks if we have a receipt for this event ID
    final result = await conn.execute(
      Sql.named(
        'SELECT 1 FROM public.billing_webhook_events WHERE event_id = @id',
      ),
      parameters: {'id': eventId},
    );
    return result.isNotEmpty;
  }

  @override
  Future<void> markWebhookProcessed(String eventId) async {
    final conn = await _conn();

    // Writes a receipt so we don't process it again
    await await conn.execute(
      Sql.named(
        'INSERT INTO public.billing_webhook_events (event_id) VALUES (@id) ON CONFLICT (event_id) DO NOTHING',
      ),
      parameters: {'id': eventId},
    );
  }

  /////////////////sADN BOX //////////////////

  /// âœ… FIXED: Find tenants whose sandbox trial has expired
  /// Checks purgeAt first, then falls back to trialEndsAt for older records.
  @override
  Future<List<String>> findExpiredSandboxTenantIds() async {
    final conn = await _pool.getAppConnection();
    final rs = await conn.execute(
      Sql.named("""
      SELECT id 
      FROM tenants 
      WHERE is_sandbox = TRUE 
        AND COALESCE(
          NULLIF(sandbox_account->>'purgeAt', '')::timestamp,
          NULLIF(sandbox_account->>'trialEndsAt', '')::timestamp
        ) < NOW()
    """),
    );
    return rs.map((r) => r[0] as String).toList();
  }

  @override
  Future<List<String>> getUserUidsByTenant(String tenantId) async {
    // âœ… FIX: Use queryUser() to talk to the 'user_profiles' database
    final result = await _pool.queryUser(
      'SELECT uid FROM users WHERE COALESCE(tenant_id::text, organization_id::text) = @tenantId',
      substitutionValues: {'tenantId': tenantId},
    );

    if (result.isEmpty) {
      return [];
    }

    return result.map((row) => row['uid'] as String).toList();
  }

  // In TenantRepositoryImpl.dart

  @override
  Future<void> deleteTenantAndUsers(String tenantId) async {
    await _pool.queryUser(
      '''
      DELETE FROM notification_device_tokens
      WHERE tenant_id::text = @tenantId
      ''',
      substitutionValues: {'tenantId': tenantId},
    );

    await _pool.queryUser(
      '''
      DELETE FROM user_notifications
      WHERE tenant_id::text = @tenantId
      ''',
      substitutionValues: {'tenantId': tenantId},
    );

    await _pool.queryUser(
      '''
      DELETE FROM tenant_users
      WHERE tenant_id::text = @tenantId
      ''',
      substitutionValues: {'tenantId': tenantId},
    );

    await _pool.queryUser(
      '''
      DELETE FROM user_invitations
      WHERE tenant_id::text = @tenantId
      ''',
      substitutionValues: {'tenantId': tenantId},
    );

    await _pool.queryUser(
      '''
      DELETE FROM connected_devices
      WHERE user_id IN (
        SELECT uid FROM users WHERE COALESCE(tenant_id::text, organization_id::text) = @tenantId
      )
      ''',
      substitutionValues: {'tenantId': tenantId},
    );

    // Step 1: Delete users from the User DB
    await _pool.queryUser(
      'DELETE FROM users WHERE COALESCE(tenant_id::text, organization_id::text) = @tenantId',
      substitutionValues: {'tenantId': tenantId},
    );

    await _pool.queryApp(
      '''
      DELETE FROM notification_settings
      WHERE tenant_id::text = @tenantId
      ''',
      substitutionValues: {'tenantId': tenantId},
    );

    await _pool.queryApp(
      '''
      DELETE FROM deployments
      WHERE tenant_id::text = @tenantId
      ''',
      substitutionValues: {'tenantId': tenantId},
    );

    await _pool.queryApp(
      '''
      DELETE FROM functions
      WHERE tenant_id::text = @tenantId
      ''',
      substitutionValues: {'tenantId': tenantId},
    );

    await _pool.queryApp(
      '''
      DELETE FROM projects
      WHERE tenant_id::text = @tenantId
      ''',
      substitutionValues: {'tenantId': tenantId},
    );

    await _pool.queryApp(
      '''
      DELETE FROM tenant_users
      WHERE tenant_id::text = @tenantId
      ''',
      substitutionValues: {'tenantId': tenantId},
    );

    await _pool.queryApp(
      '''
      DELETE FROM connected_devices
      WHERE user_id IN (
        SELECT uid FROM users WHERE organization_id::text = @tenantId
      )
      ''',
      substitutionValues: {'tenantId': tenantId},
    );

    await _pool.queryApp(
      '''
      DELETE FROM users
      WHERE organization_id::text = @tenantId
      ''',
      substitutionValues: {'tenantId': tenantId},
    );

    await _pool.queryApp(
      '''
      DELETE FROM organizations
      WHERE id::text = @tenantId
      ''',
      substitutionValues: {'tenantId': tenantId},
    );

    // Step 2: Delete the tenant from the App DB
    await _pool.queryApp(
      'DELETE FROM tenants WHERE id::text = @tenantId',
      substitutionValues: {'tenantId': tenantId},
    );
  }

  // ===== GCS Bucket Link =====
  @override
  Future<void> updateGcsBucketName({
    required String tenantId,
    required String bucketName,
  }) async {
    final conn = await _conn();
    await conn.execute(
      Sql.named('''
        UPDATE public.tenants
        SET gcs_bucket_name = @bucket,
            updated_at = now()
        WHERE id = @id
      '''),
      parameters: {'id': tenantId, 'bucket': bucketName},
    );
  }

  @override
  Future<String?> getLinkedBucketName(String tenantId) async {
    final conn = await _conn();
    final rs = await conn.execute(
      Sql.named(
        'SELECT gcs_bucket_name FROM public.tenants WHERE id=@id LIMIT 1',
      ),
      parameters: {'id': tenantId},
    );
    if (rs.isEmpty) return null;
    final v = rs.first.toColumnMap()['gcs_bucket_name'];
    if (v == null) return null;
    return v as String;
  }

  Future<Tenant?> getTenantByOwnerId(String ownerId) async {
    final conn = await _conn();
    final rs = await conn.execute(
      Sql.named('''
      SELECT
        id,
        name,
        primary_email,
        contact_name,
        owner_id,
        is_active,
        is_sandbox,
        subscription,
        sandbox_account,
        created_at,
        updated_at,
        stripe_customer_id,
        stripe_customer_name
      FROM public.tenants
      WHERE owner_id = @owner_id
      LIMIT 1
    '''),
      parameters: {'owner_id': ownerId},
    );

    if (rs.isEmpty) return null;

    return Tenant.fromMap(rs.first.toColumnMap().cast<String, dynamic>());
  }
}
