import 'dart:convert';

/// Core entity — one row per provider per project in `project_integrations`.
class Integration {
  final int? id;
  final String projectId;
  final String provider; // 'aws' | 'gcp' | 'azure'
  final String?
  accountIdentifier; // AWS account ID / GCP email / Azure tenant ID
  final Map<String, dynamic>? config;
  final String
  status; // 'pending_verification' | 'connected' | 'disconnected' | 'error'
  final DateTime createdAt;
  final DateTime updatedAt;

  const Integration({
    this.id,
    required this.projectId,
    required this.provider,
    this.accountIdentifier,
    this.config,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
  });

  // ── serialisation ───────────────────────────────────────────────────────────

  /// Safe for HTTP responses — strips all encrypted fields.
  Map<String, dynamic> toJson() {
    const sensitiveKeys = {
      'encrypted_secret',
      'encrypted_key',
      'client_secret',
    };
    final safeConfig = config == null
        ? null
        : Map<String, dynamic>.fromEntries(
            config!.entries.where((e) => !sensitiveKeys.contains(e.key)),
          );
    final responseAccountIdentifier = _resolveResponseAccountIdentifier(
      safeConfig,
    );
    return {
      if (id != null) 'id': id,
      'project_id': projectId,
      'provider': provider,
      if (responseAccountIdentifier != null)
        'account_identifier': responseAccountIdentifier,
      if (safeConfig != null) 'config': safeConfig,
      'status': status,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
    };
  }

  factory Integration.fromJson(Map<String, dynamic> json) => Integration(
    id: json['id'] as int?,
    projectId: json['project_id'] as String,
    provider: json['provider'] as String,
    accountIdentifier: json['account_identifier'] as String?,
    config: json['config'] == null
        ? null
        : (json['config'] is String
              ? Map<String, dynamic>.from(
                  jsonDecode(json['config'] as String) as Map,
                )
              : Map<String, dynamic>.from(json['config'] as Map)),
    status: json['status'] as String,
    createdAt: DateTime.parse(json['created_at'] as String),
    updatedAt: DateTime.parse(json['updated_at'] as String),
  );

  // ── helpers ────────────────────────────────────────────────────────────────

  bool get isConnected => status == 'connected';
  bool get isPendingVerification => status == 'pending_verification';
  bool get isAzureWif =>
      provider == 'azure' &&
      config?['auth_type'] == 'workload_identity_federation';

  String? _resolveResponseAccountIdentifier(Map<String, dynamic>? safeConfig) {
    if (provider.toLowerCase() != 'gcp') {
      return accountIdentifier;
    }

    final configuredServiceAccount =
        safeConfig?['service_account_email']?.toString().trim() ?? '';
    if (configuredServiceAccount.isNotEmpty) {
      return configuredServiceAccount;
    }

    return accountIdentifier;
  }

  Integration copyWith({
    int? id,
    String? projectId,
    String? provider,
    String? accountIdentifier,
    Map<String, dynamic>? config,
    String? status,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => Integration(
    id: id ?? this.id,
    projectId: projectId ?? this.projectId,
    provider: provider ?? this.provider,
    accountIdentifier: accountIdentifier ?? this.accountIdentifier,
    config: config ?? this.config,
    status: status ?? this.status,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}
