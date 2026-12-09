import 'dart:convert';
import 'dart:io';

import 'package:dartcloudfunctions_api/config/app_config.dart';
import 'package:dartcloudfunctions_api/database/postgress_pool.dart';
import 'package:dartcloudfunctions_api/modules/billing/subscription_snapshot_reconciler.dart';
import 'package:dartcloudfunctions_api/modules/auth/password_reset_email_sender.dart';
import 'package:dartcloudfunctions_core/entities/tenant.dart';
import 'package:dartcloudfunctions_core/entities/user.dart';
import 'package:dartcloudfunctions_core/repository.dart';
import 'package:dartcloudfunctions_core/services/firebase_admin_helper.dart';
import 'package:dartcloudfunctions_core/services/unique_id_generate_service.dart';
import 'package:dartcloudfunctions_infra/persistence/tenant_repository_impl.dart';
import 'package:ds_standard_features/ds_standard_features.dart' as LOGGING;
import 'package:firebase_dart_admin_auth_sdk/firebase_dart_admin_auth_sdk.dart';
import 'package:postgres/postgres.dart';

class AuthService {
  final Future<AppConfiguration> _config;
  final PostgresPool _pool;
  TenantRepository? _tenantRepoCache;
  SubscriptionSnapshotReconciler? _subscriptionReconcilerCache;
  final logger = LOGGING.Logger('DartCloudFunctions');

  AuthService(this._config, this._pool);

  Future<TenantRepository> _tenantRepo() async {
    if (_tenantRepoCache != null) return _tenantRepoCache!;
    _tenantRepoCache = TenantRepositoryImpl.withPool(_pool);
    return _tenantRepoCache!;
  }

  Future<SubscriptionSnapshotReconciler> _subscriptionReconciler() async {
    if (_subscriptionReconcilerCache != null) {
      return _subscriptionReconcilerCache!;
    }
    _subscriptionReconcilerCache = SubscriptionSnapshotReconciler.fromConfig(
      await _config,
      await _tenantRepo(),
    );
    return _subscriptionReconcilerCache!;
  }

  Future<Map<String, dynamic>> verifyIdToken(String idToken) async {
    try {
      final auth = FirebaseApp.instance.getAuth();
      final decoded = await auth.verifyIdToken(idToken);
      logger.info('Token verified for user: ${decoded['uid']}');
      return decoded;
    } catch (e) {
      throw FirebaseAuthException(
        code: 'token-verification-failed',
        message: 'Failed to verify ID token: $e',
      );
    }
  }

  Future<Map<String, dynamic>> signUp(
    String uid, {
    String? name,
    String? userEmail,
  }) async {
    final data = await ensureUserTenant(
      uid,
      name: name,
      userEmail: userEmail,
      provider: 'password',
    );
    return _buildAuthResponse(
      uid,
      isNewUser: true,
      preferredTenantId: data['tenant_id']?.toString(),
    );
  }

  Future<Map<String, dynamic>> login(
    String uid, {
    String? preferredTenantId,
  }) async {
    final user = await _getUser(uid);
    if (user == null) {
      throw Exception('User not found. Please sign up first.');
    }
    if (!user.isActive) {
      throw StateError(
        'Account deactivated: This account has been removed from its organization or deactivated.',
      );
    }

    return _buildAuthResponse(
      uid,
      isNewUser: false,
      preferredTenantId: preferredTenantId,
    );
  }

  Future<Map<String, dynamic>> providerSignIn(
    String uid,
    String name,
    String email,
    String provider, {
    String? preferredTenantId,
  }) async {
    logger.info('Provider sign-in: $provider for $uid with email: $email');

    final data = await ensureUserTenant(
      uid,
      name: name,
      userEmail: email,
      provider: provider,
    );

    return _buildAuthResponse(
      uid,
      isNewUser: data['is_new_user'] == true,
      preferredTenantId: preferredTenantId?.trim().isNotEmpty == true
          ? preferredTenantId
          : data['tenant_id']?.toString(),
    );
  }

  Future<void> sendPasswordReset(String email) async {
    final config = await _config;
    await IdentityToolkitPasswordResetEmailSender(
      apiKey: config.firebaseWebApiKey,
      httpReferer: config.adminAppBaseUrl.isNotEmpty
          ? config.adminAppBaseUrl
          : config.publicAppBaseUrl,
    ).sendPasswordResetEmail(email);
  }

  Future<Map<String, dynamic>> logout(String uid) async {
    final auth = FirebaseApp.instance.getAuth();
    await auth.revokeToken(uid);
    return {'uid': uid, 'message': 'Logout successful'};
  }

  Future<UserModel?> _getUser(String uid) async {
    final conn = await _pool.getUserConnection();
    final rs = await conn.execute(
      Sql.named('SELECT * FROM users WHERE uid = @uid'),
      parameters: {'uid': uid},
    );
    if (rs.isEmpty) return null;
    return UserModel.fromJson(rs.first.toColumnMap());
  }

  Future<UserModel?> _getUserByEmail(String email) async {
    final conn = await _pool.getUserConnection();
    final rs = await conn.execute(
      Sql.named(
        'SELECT * FROM users WHERE LOWER(email) = LOWER(@email) LIMIT 1',
      ),
      parameters: {'email': email},
    );
    if (rs.isEmpty) return null;
    return UserModel.fromJson(rs.first.toColumnMap());
  }

  Future<Map<String, dynamic>> _buildAuthResponse(
    String uid, {
    required bool isNewUser,
    String? preferredTenantId,
  }) async {
    final user = await _getUser(uid);
    if (user == null) {
      throw Exception('User not found. Please sign up first.');
    }

    final tenantAccess = await resolveTenantAccess(
      uid,
      preferredTenantId: preferredTenantId,
      strictPreferredTenant: false,
    );
    final activeTenantId = tenantAccess['tenant_id']?.toString();
    final memberships =
        tenantAccess['memberships'] as List<Map<String, dynamic>>? ??
        const <Map<String, dynamic>>[];
    final subscription = await getTenantSubscription(
      uid,
      tenantId: activeTenantId,
    );

    return {
      'user': user.toJson(),
      'subscription': subscription,
      'tenants': memberships,
      'active_tenant_id': activeTenantId,
      'active_tenant_name': tenantAccess['tenant_name']?.toString(),
      'active_tenant_role': tenantAccess['role']?.toString() ?? user.role,
      'canonical_tenant_id':
          tenantAccess['canonical_tenant_id']?.toString() ??
          _resolveTenantId(user),
      'canonical_role': user.role,
      'is_new_user': isNewUser,
    };
  }

  String? _resolveTenantId(UserModel? user) {
    final tenantId = user?.tenantId?.trim();
    if (tenantId != null && tenantId.isNotEmpty) {
      return tenantId;
    }

    final organizationId = user?.organizationId?.trim();
    if (organizationId != null && organizationId.isNotEmpty) {
      return organizationId;
    }

    return null;
  }

  String _normalizeTenantRole(String? role) {
    const allowed = {'owner', 'admin', 'editor', 'viewer'};
    final normalized = role?.trim().toLowerCase();
    if (normalized == null || !allowed.contains(normalized)) {
      return 'viewer';
    }
    return normalized;
  }

  Future<void> _ensureTenantMembership(
    Connection conn, {
    required int userId,
    required String tenantId,
    required String role,
  }) async {
    final normalizedTenantId = tenantId.trim();
    if (normalizedTenantId.isEmpty) {
      return;
    }

    await conn.execute(
      Sql.named('''
        INSERT INTO tenant_users (
          tenant_id,
          user_id,
          role,
          joined_at,
          created_at,
          updated_at
        ) VALUES (
          @tenantId,
          @userId,
          @role,
          NOW(),
          NOW(),
          NOW()
        )
        ON CONFLICT (tenant_id, user_id)
        DO UPDATE SET
          role = EXCLUDED.role,
          updated_at = NOW()
      '''),
      parameters: {
        'tenantId': normalizedTenantId,
        'userId': userId,
        'role': _normalizeTenantRole(role),
      },
    );
  }

  Future<List<Map<String, dynamic>>> _loadTenantMembershipRows(
    Connection conn,
    int userId,
  ) async {
    final rs = await conn.execute(
      Sql.named('''
        SELECT tenant_id, role, joined_at
        FROM tenant_users
        WHERE user_id = @userId
        ORDER BY joined_at ASC
      '''),
      parameters: {'userId': userId},
    );

    return rs.map((row) => row.toColumnMap()).toList();
  }

  Future<List<Map<String, dynamic>>> getUserTenantMemberships(
    String uid,
  ) async {
    final user = await _getUser(uid);
    if (user == null) {
      return const [];
    }

    final conn = await _pool.getUserConnection();
    final canonicalTenantId = _resolveTenantId(user);
    if (canonicalTenantId != null) {
      await _ensureTenantMembership(
        conn,
        userId: user.id,
        tenantId: canonicalTenantId,
        role: user.role,
      );
    }

    final membershipRows = await _loadTenantMembershipRows(conn, user.id);
    final repo = await _tenantRepo();

    final memberships = <Map<String, dynamic>>[];
    for (final row in membershipRows) {
      final tenantId = row['tenant_id']?.toString();
      if (tenantId == null || tenantId.isEmpty) {
        continue;
      }

      final tenant = await repo.getTenantById(tenantId);
      memberships.add({
        'tenant_id': tenantId,
        'tenant_name': tenant?.name,
        'subscription': normalizeAuthSubscriptionPayload(
          tenant?.subscription?.toJson(),
        ),
        'role': _normalizeTenantRole(
          tenant?.ownerId == uid ? 'owner' : row['role']?.toString(),
        ),
        'joined_at': (row['joined_at'] as DateTime?)?.toIso8601String(),
        'owner_id': tenant?.ownerId,
      });
    }

    return memberships;
  }

  Future<Map<String, dynamic>> resolveTenantAccess(
    String uid, {
    String? preferredTenantId,
    bool strictPreferredTenant = true,
  }) async {
    final user = await _getUser(uid);
    if (user == null) {
      throw Exception('User not found. Please sign up first.');
    }
    if (!user.isActive) {
      throw StateError(
        'Account deactivated: This account has been removed from its organization or deactivated.',
      );
    }

    final canonicalTenantId = _resolveTenantId(user);
    final memberships = await getUserTenantMemberships(uid);
    if (memberships.isEmpty) {
      throw StateError(
        'User $uid has no tenant memberships. Run the tenant membership migration before signing in.',
      );
    }

    final activeMembership = selectActiveTenantMembership(
      uid: uid,
      memberships: memberships,
      canonicalTenantId: canonicalTenantId,
      preferredTenantId: preferredTenantId,
      strictPreferredTenant: strictPreferredTenant,
    );

    return {
      'tenant_id': activeMembership['tenant_id']?.toString(),
      'tenant_name': activeMembership['tenant_name']?.toString(),
      'role': activeMembership['role']?.toString() ?? user.role,
      'canonical_tenant_id': canonicalTenantId,
      'memberships': memberships,
    };
  }

  Future<Map<String, dynamic>> ensureUserTenant(
    String uid, {
    String? provider,
    String? name,
    String? userEmail,
  }) async {
    final conn = await _pool.getUserConnection();
    final repo = await _tenantRepo();
    var existingUser = await _getUser(uid);
    final now = DateTime.now().toUtc();

    late UserModel user;
    Tenant? tenant;

    final email = normalizeEmailCandidate(userEmail ?? existingUser?.email);
    if (email == null) {
      throw Exception(
        'Cannot create account: canonical user email is missing for uid $uid.',
      );
    }

    var emailMatchedUser = existingUser;
    if (existingUser == null) {
      emailMatchedUser = await _getUserByEmail(email);
      existingUser = emailMatchedUser;
    }

    if (existingUser != null && !existingUser.isActive) {
      throw StateError(
        'Account deactivated: This account has been removed from its organization or deactivated.',
      );
    }

    final isNewUser = existingUser == null;

    if (existingUser != null) {
      user = existingUser;
      final linkedTenantId = _requireTenantId(user, user.uid);
      final linkedTenant = await repo.getTenantById(linkedTenantId);
      if (linkedTenant == null) {
        throw StateError(
          'User ${user.uid} is linked to missing tenant $linkedTenantId.',
        );
      }
      tenant = linkedTenant;
    }

    final displayName =
        name ??
        existingUser?.displayName ??
        tenant?.contactName ??
        (provider != null
            ? '${provider.capitalize()}_user_${uid.substring(0, 8)}'
            : 'User-${uid.substring(0, 8)}');

    if (existingUser == null) {
      tenant = await repo.createTenant(
        Tenant(
          id: generateSafeUniqueId(),
          name: "$displayName's Tenant",
          primaryEmail: email,
          contactName: displayName,
          ownerId: uid,
          isActive: true,
          isSandbox: false,
          subscription: null,
          sandboxAccount: null,
          stripeCustomerId: null,
          stripeCustomerName: null,
          createdAt: now,
          updatedAt: now,
        ),
      );

      await conn.execute(
        Sql.named('''
          INSERT INTO users (
            uid, email, display_name, role, user_type, is_active, language, tenant_id, organization_id, created_at, updated_at
          )
          VALUES (@uid, @email, @display, 'owner', 'user', TRUE, 'en', @tenantId, @tenantId, NOW(), NOW())
        '''),
        parameters: {
          'uid': uid,
          'email': email,
          'display': displayName,
          'tenantId': tenant.id,
        },
      );

      logger.info('Created new user: $uid with email: $email');

      final userRs = await conn.execute(
        Sql.named('SELECT * FROM users WHERE uid = @uid'),
        parameters: {'uid': uid},
      );
      user = UserModel.fromJson(userRs.first.toColumnMap());
      await _ensureTenantMembership(
        conn,
        userId: user.id,
        tenantId: tenant.id,
        role: 'owner',
      );
    }

    if (emailMatchedUser != null && emailMatchedUser.uid != uid) {
      await _relinkUserAccount(
        conn,
        repo: repo,
        existingUser: emailMatchedUser,
        tenant: tenant,
        newUid: uid,
        canonicalEmail: email,
        displayName: displayName,
      );

      final relinkedUser = await _getUser(uid);
      if (relinkedUser == null) {
        throw StateError('Failed to relink existing user for email $email.');
      }
      user = relinkedUser;
    }

    await _syncCanonicalEmail(
      conn,
      uid: uid,
      tenant: tenant!,
      currentUserEmail: existingUser?.email,
      canonicalEmail: email,
    );

    await conn.execute(
      Sql.named('''
        UPDATE users
        SET tenant_id = @tenantId,
            organization_id = @tenantId,
            updated_at = NOW()
        WHERE uid = @uid
      '''),
      parameters: {'tenantId': tenant.id, 'uid': uid},
    );

    final refreshedUserRs = await conn.execute(
      Sql.named('SELECT * FROM users WHERE uid = @uid LIMIT 1'),
      parameters: {'uid': uid},
    );
    if (refreshedUserRs.isNotEmpty) {
      user = UserModel.fromJson(refreshedUserRs.first.toColumnMap());
    }

    final effectiveTenantId = _resolveTenantId(user);
    if (effectiveTenantId != null) {
      await _ensureTenantMembership(
        conn,
        userId: user.id,
        tenantId: effectiveTenantId,
        role: user.role,
      );
    }

    final tenantSummary = {'id': tenant.id, 'name': tenant.name};

    return {
      'user': user.toJson(),
      'tenant': tenant.toJson(),
      'organization': tenantSummary,
      'tenant_id': tenant.id,
      'is_new_user': isNewUser,
    };
  }

  Future<Map<String, dynamic>> getTenantSubscription(
    String uid, {
    String? tenantId,
  }) async {
    final repo = await _tenantRepo();
    final effectiveTenantId = tenantId?.trim().isNotEmpty == true
        ? tenantId!.trim()
        : _requireTenantId(await _getUser(uid), uid);
    final tenant = await repo.getTenantById(effectiveTenantId);
    if (tenant == null) {
      throw StateError(
        'User $uid is linked to missing tenant $effectiveTenantId.',
      );
    }

    final reconciledTenant = await (await _subscriptionReconciler()).reconcile(
      tenant,
    );

    if (reconciledTenant.subscription != null) {
      return normalizeAuthSubscriptionPayload(
        reconciledTenant.subscription!.toJson(),
      );
    }

    return normalizeAuthSubscriptionPayload(null);
  }

  String? canonicalEmailFromUserData(
    Map<String, dynamic> userData, {
    String? fallbackEmail,
  }) {
    final user = userData['user'];
    if (user is Map) {
      final userEmail = normalizeEmailCandidate(user['email']?.toString());
      if (userEmail != null) {
        return userEmail;
      }
    }

    final tenant = userData['tenant'];
    if (tenant is Map) {
      final tenantEmail = normalizeEmailCandidate(
        tenant['primary_email']?.toString() ??
            tenant['primaryEmail']?.toString(),
      );
      if (tenantEmail != null) {
        return tenantEmail;
      }
    }

    return normalizeEmailCandidate(fallbackEmail);
  }

  Future<String?> resolveVerifiedEmail(
    String uid,
    Map<String, dynamic> decodedToken, {
    String? preferredEmail,
    bool allowSyntheticEmail = false,
    bool allowExternalLookup = true,
  }) async {
    final extracted = extractVerifiedEmailCandidate(
      decodedToken,
      preferredEmail: preferredEmail,
      allowSyntheticEmail: allowSyntheticEmail,
    );
    if (extracted != null) {
      return extracted;
    }

    final existingUser = await _getUser(uid);
    final userEmail = normalizeEmailCandidate(existingUser?.email);
    if (userEmail != null && !isSyntheticAuthEmail(userEmail)) {
      return userEmail;
    }

    final linkedTenantId = existingUser?.tenantId;
    if (linkedTenantId != null && linkedTenantId.isNotEmpty) {
      final linkedTenant = await (await _tenantRepo()).getTenantById(
        linkedTenantId,
      );
      final linkedTenantEmail = normalizeEmailCandidate(
        linkedTenant?.primaryEmail,
      );
      if (linkedTenantEmail != null &&
          !isSyntheticAuthEmail(linkedTenantEmail)) {
        return linkedTenantEmail;
      }
    }

    if (!allowExternalLookup) {
      return null;
    }

    try {
      final helper = FirebaseAdminHelper(FirebaseApp.instance.getAuth());
      final userRecord = await helper.getUserByUid(uid);
      final lookupEmail = extractLookupEmailCandidate(userRecord);
      if (lookupEmail != null) {
        return lookupEmail;
      }
    } catch (e) {
      logger.warning('Email lookup failed for $uid via Firebase Admin SDK: $e');
    }

    try {
      return await _resolveEmailFromCloudIdentity(uid, decodedToken);
    } catch (e) {
      logger.warning('Email lookup failed for $uid via Cloud Identity: $e');
      return null;
    }
  }

  Future<void> _syncCanonicalEmail(
    Connection conn, {
    required String uid,
    required Tenant? tenant,
    required String? currentUserEmail,
    required String canonicalEmail,
  }) async {
    if (_shouldReplaceStoredEmail(currentUserEmail, canonicalEmail)) {
      await conn.execute(
        Sql.named('''
          UPDATE users
          SET email = @email,
              updated_at = NOW()
          WHERE uid = @uid
        '''),
        parameters: {'uid': uid, 'email': canonicalEmail},
      );
    }

    if (tenant != null &&
        _shouldReplaceStoredEmail(tenant.primaryEmail, canonicalEmail)) {
      await (await _tenantRepo()).updateTenant(tenant.id, {
        'primary_email': canonicalEmail,
      });
    }
  }

  Future<void> _relinkUserAccount(
    Connection conn, {
    required TenantRepository repo,
    required UserModel existingUser,
    required Tenant? tenant,
    required String newUid,
    required String canonicalEmail,
    required String displayName,
  }) async {
    final effectiveTenantId =
        tenant?.id ?? existingUser.tenantId ?? existingUser.organizationId;

    await conn.execute(
      Sql.named('''
        UPDATE users
        SET uid = @newUid,
            email = @email,
            display_name = @displayName,
            tenant_id = COALESCE(tenant_id, @tenantId),
            organization_id = COALESCE(organization_id, @tenantId),
            updated_at = NOW(),
            last_sign_in_at = NOW()
        WHERE id = @id
      '''),
      parameters: {
        'id': existingUser.id,
        'newUid': newUid,
        'email': canonicalEmail,
        'displayName': displayName,
        'tenantId': effectiveTenantId,
      },
    );

    if (tenant != null && tenant.ownerId != newUid) {
      await repo.updateTenant(tenant.id, {'owner_id': newUid});
    }
  }

  Future<String?> _resolveEmailFromCloudIdentity(
    String uid,
    Map<String, dynamic> decodedToken,
  ) async {
    final accessToken = await _fetchMetadataAccessToken();
    final projectId = (await _config).firebaseProjectId;
    final userRecord = await _lookupIdentityUser(
      uid: uid,
      projectId: projectId,
      accessToken: accessToken,
    );

    final lookupEmail = extractLookupEmailCandidate(userRecord);
    if (lookupEmail != null) {
      return lookupEmail;
    }

    final googleId = extractGoogleIdentityId(decodedToken, userRecord);
    if (googleId == null) {
      return null;
    }

    return await _lookupGoogleEmailByIdentityId(
      googleId: googleId,
      accessToken: accessToken,
    );
  }
}

Map<String, dynamic> selectActiveTenantMembership({
  required String uid,
  required List<Map<String, dynamic>> memberships,
  required String? canonicalTenantId,
  String? preferredTenantId,
  bool strictPreferredTenant = true,
}) {
  if (memberships.isEmpty) {
    throw StateError(
      'User $uid has no tenant memberships. Run the tenant membership migration before signing in.',
    );
  }

  final normalizedPreferredTenantId = preferredTenantId?.trim();
  if (normalizedPreferredTenantId != null &&
      normalizedPreferredTenantId.isNotEmpty) {
    for (final membership in memberships) {
      if (membership['tenant_id']?.toString() == normalizedPreferredTenantId) {
        return membership;
      }
    }

    if (strictPreferredTenant) {
      throw StateError(
        'User $uid is not a member of tenant $normalizedPreferredTenantId.',
      );
    }
  }

  return memberships.cast<Map<String, dynamic>?>().firstWhere(
    (membership) => membership?['tenant_id']?.toString() == canonicalTenantId,
    orElse: () => memberships.first,
  )!;
}

String _requireTenantId(UserModel? user, String uid) {
  final tenantId = user?.tenantId?.trim();
  if (tenantId == null || tenantId.isEmpty) {
    throw StateError(
      'User $uid is missing a canonical tenant_id link. Run the tenant identity migration before signing in.',
    );
  }
  return tenantId;
}

String? extractSignInProvider(Map<String, dynamic> decodedToken) {
  final firebaseMap = decodedToken['firebase'];
  if (firebaseMap is! Map) {
    return null;
  }

  return firebaseMap['sign_in_provider']?.toString();
}

String? extractVerifiedEmailCandidate(
  Map<String, dynamic> decodedToken, {
  String? preferredEmail,
  bool allowSyntheticEmail = false,
}) {
  final candidates = <String?>[
    preferredEmail,
    decodedToken['email']?.toString(),
  ];

  final firebaseMap = decodedToken['firebase'];
  if (firebaseMap is Map) {
    final identities = firebaseMap['identities'];
    if (identities is Map) {
      final directEmails = identities['email'];
      if (directEmails is List) {
        for (final value in directEmails) {
          candidates.add(value?.toString());
        }
      }

      for (final values in identities.values) {
        if (values is! List) {
          continue;
        }

        for (final value in values) {
          final email = value?.toString();
          if (email != null && email.contains('@')) {
            candidates.add(email);
          }
        }
      }
    }
  }

  final claims = decodedToken['claims'];
  if (claims is Map) {
    candidates.add(claims['email']?.toString());
  }

  for (final candidate in candidates) {
    final normalized = normalizeEmailCandidate(candidate);
    if (normalized != null &&
        (allowSyntheticEmail || !isSyntheticAuthEmail(normalized))) {
      return normalized;
    }
  }

  return null;
}

String? extractLookupEmailCandidate(Map<String, dynamic> userRecord) {
  final candidates = <String?>[
    userRecord['email']?.toString(),
    userRecord['rawId']?.toString(),
    userRecord['federatedId']?.toString(),
  ];

  final providerInfoList = userRecord['providerUserInfo'];
  if (providerInfoList is List) {
    for (final providerInfo in providerInfoList) {
      if (providerInfo is Map) {
        candidates.add(providerInfo['email']?.toString());
        candidates.add(providerInfo['rawId']?.toString());
        candidates.add(providerInfo['federatedId']?.toString());
      }
    }
  }

  for (final candidate in candidates) {
    final normalized = normalizeEmailCandidate(candidate);
    if (_looksLikeEmailAddress(normalized) &&
        !isSyntheticAuthEmail(normalized)) {
      return normalized;
    }
  }

  return null;
}

String? extractGoogleIdentityId(
  Map<String, dynamic> decodedToken, [
  Map<String, dynamic>? userRecord,
]) {
  final providerInfoList = userRecord?['providerUserInfo'];
  if (providerInfoList is List) {
    for (final providerInfo in providerInfoList) {
      if (providerInfo is! Map) {
        continue;
      }

      if (providerInfo['providerId']?.toString() != 'google.com') {
        continue;
      }

      final rawId = normalizeEmailCandidate(providerInfo['rawId']?.toString());
      if (rawId != null && !_looksLikeEmailAddress(rawId)) {
        return rawId;
      }

      final federatedId = normalizeEmailCandidate(
        providerInfo['federatedId']?.toString(),
      );
      if (federatedId != null && !_looksLikeEmailAddress(federatedId)) {
        return federatedId;
      }
    }
  }

  final firebaseMap = decodedToken['firebase'];
  if (firebaseMap is! Map) {
    return null;
  }

  final identities = firebaseMap['identities'];
  if (identities is! Map) {
    return null;
  }

  final googleIds = identities['google.com'];
  if (googleIds is! List || googleIds.isEmpty) {
    return null;
  }

  final googleId = normalizeEmailCandidate(googleIds.first?.toString());
  if (googleId == null || _looksLikeEmailAddress(googleId)) {
    return null;
  }

  return googleId;
}

String? normalizeEmailCandidate(String? email) {
  final trimmed = email?.trim();
  if (trimmed == null || trimmed.isEmpty) {
    return null;
  }

  return trimmed;
}

bool isSyntheticAuthEmail(String? email) {
  final normalized = normalizeEmailCandidate(email)?.toLowerCase();
  if (normalized == null) {
    return false;
  }

  return normalized.endsWith('.noemail.com') ||
      RegExp(
        r'^[a-z0-9_-]+@(google|github|microsoft|provider)\.(com|org|net)$',
      ).hasMatch(normalized);
}

bool _looksLikeEmailAddress(String? email) {
  final normalized = normalizeEmailCandidate(email);
  if (normalized == null) {
    return false;
  }

  return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(normalized);
}

bool _shouldReplaceStoredEmail(String? existingEmail, String canonicalEmail) {
  final existing = normalizeEmailCandidate(existingEmail);
  final canonical = normalizeEmailCandidate(canonicalEmail);
  if (canonical == null) {
    return false;
  }

  if (existing == null) {
    return true;
  }

  if (existing.toLowerCase() == canonical.toLowerCase()) {
    return false;
  }

  return isSyntheticAuthEmail(existing) && !isSyntheticAuthEmail(canonical);
}

Future<String> _fetchMetadataAccessToken() async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(
      Uri.parse(
        'http://metadata.google.internal/computeMetadata/v1/instance/service-accounts/default/token',
      ),
    );
    request.headers.set('Metadata-Flavor', 'Google');

    final response = await request.close();
    final body = await response.transform(utf8.decoder).join();
    if (response.statusCode != 200) {
      throw HttpException(
        'Metadata token lookup failed with ${response.statusCode}',
      );
    }

    final payload = jsonDecode(body) as Map<String, dynamic>;
    final accessToken = payload['access_token']?.toString().trim();
    if (accessToken == null || accessToken.isEmpty) {
      throw Exception('Metadata token response missing access_token');
    }

    return accessToken;
  } finally {
    client.close();
  }
}

Future<Map<String, dynamic>> _lookupIdentityUser({
  required String uid,
  required String projectId,
  required String accessToken,
}) async {
  final client = HttpClient();
  try {
    final request = await client.postUrl(
      Uri.parse(
        'https://identitytoolkit.googleapis.com/v1/projects/$projectId/accounts:lookup',
      ),
    );
    request.headers.set('Authorization', 'Bearer $accessToken');
    request.headers.set('Content-Type', 'application/json');
    request.write(
      jsonEncode({
        'localId': [uid],
      }),
    );

    final response = await request.close();
    final body = await response.transform(utf8.decoder).join();
    if (response.statusCode != 200) {
      throw HttpException(
        'Identity Toolkit lookup failed with ${response.statusCode}: $body',
      );
    }

    final payload = jsonDecode(body) as Map<String, dynamic>;
    final users = payload['users'] as List<dynamic>?;
    if (users == null || users.isEmpty) {
      throw StateError('Identity Toolkit lookup returned no users for $uid');
    }

    return Map<String, dynamic>.from(users.first as Map);
  } finally {
    client.close();
  }
}

Future<String?> _lookupGoogleEmailByIdentityId({
  required String googleId,
  required String accessToken,
}) async {
  final peopleEmail = await _lookupGoogleEmailFromPeopleApi(
    googleId: googleId,
    accessToken: accessToken,
  );
  if (peopleEmail != null) {
    return peopleEmail;
  }

  return _lookupGoogleEmailFromDirectoryApi(
    googleId: googleId,
    accessToken: accessToken,
  );
}

Future<String?> _lookupGoogleEmailFromPeopleApi({
  required String googleId,
  required String accessToken,
}) async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(
      Uri.parse(
        'https://people.googleapis.com/v1/people/$googleId?personFields=emailAddresses',
      ),
    );
    request.headers.set('Authorization', 'Bearer $accessToken');

    final response = await request.close();
    final body = await response.transform(utf8.decoder).join();
    if (response.statusCode != 200) {
      return null;
    }

    final payload = jsonDecode(body) as Map<String, dynamic>;
    final emailAddresses = payload['emailAddresses'] as List<dynamic>?;
    if (emailAddresses == null || emailAddresses.isEmpty) {
      return null;
    }

    final first = emailAddresses.first;
    if (first is! Map) {
      return null;
    }

    final email = normalizeEmailCandidate(first['value']?.toString());
    if (_looksLikeEmailAddress(email) && !isSyntheticAuthEmail(email)) {
      return email;
    }
    return null;
  } finally {
    client.close();
  }
}

Future<String?> _lookupGoogleEmailFromDirectoryApi({
  required String googleId,
  required String accessToken,
}) async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(
      Uri.parse(
        'https://admin.googleapis.com/admin/directory/v1/users/$googleId',
      ),
    );
    request.headers.set('Authorization', 'Bearer $accessToken');

    final response = await request.close();
    final body = await response.transform(utf8.decoder).join();
    if (response.statusCode != 200) {
      return null;
    }

    final payload = jsonDecode(body) as Map<String, dynamic>;
    final email = normalizeEmailCandidate(payload['primaryEmail']?.toString());
    if (_looksLikeEmailAddress(email) && !isSyntheticAuthEmail(email)) {
      return email;
    }
    return null;
  } finally {
    client.close();
  }
}

Map<String, dynamic> normalizeAuthSubscriptionPayload(
  Map<String, dynamic>? subscription,
) {
  final normalized = <String, dynamic>{
    'plan': 'none',
    'status': 'inactive',
    'billingCycle': 'annual',
    'trialEndDate': null,
    'externalId': null,
    'canceledAt': null,
  };

  if (subscription == null) {
    return normalized;
  }

  for (final entry in subscription.entries) {
    normalized[entry.key] = entry.value;
  }

  final plan = normalized['plan']?.toString().trim() ?? '';
  if (plan.isEmpty) {
    normalized['plan'] = 'none';
  }

  final status = normalized['status']?.toString().trim() ?? '';
  if (status.isEmpty) {
    normalized['status'] = 'inactive';
  }

  final billingCycle = normalized['billingCycle']?.toString().trim() ?? '';
  if (billingCycle.isEmpty) {
    normalized['billingCycle'] = 'annual';
  }

  return normalized;
}

extension StringExtension on String {
  String capitalize() {
    if (isEmpty) return this;
    return '${this[0].toUpperCase()}${substring(1).toLowerCase()}';
  }
}
