import 'dart:convert';

import 'package:postgres/postgres.dart';
import 'sandbox_account.dart';
import 'package:dartcloudfunctions_core/value_objects/tenant_subscription.dart';

class Tenant {
  final String id;
  final String name;
  final String primaryEmail;
  final String? contactName;
  final String ownerId;

  // Stripe fields
  final String? stripeCustomerId;
  final String? stripeCustomerName;

  // ✅ RENAMED: from 'subscriptionTier' to 'subscription' to match your Repository
  final TenantSubscription? subscription;

  final bool isActive;
  final bool isSandbox;
  final DateTime createdAt;
  final DateTime updatedAt;

  // ✅ ADDED: Sandbox Configuration
  final SandboxAccount? sandboxAccount;

  Tenant({
    required this.id,
    required this.name,
    required this.primaryEmail,
    this.contactName,
    required this.ownerId,
    this.stripeCustomerId,
    this.stripeCustomerName,
    this.subscription,
    required this.isActive,
    required this.isSandbox,
    required this.createdAt,
    required this.updatedAt,
    this.sandboxAccount,
  });

  /// Build from Map (DB or JSON)
  factory Tenant.fromMap(Map<String, dynamic> map) {
    final subscriptionPayload = _decodeJsonObject(map['subscription']);
    final sandboxPayload = _decodeJsonObject(map['sandbox_account']);

    return Tenant(
      id: map['id'] as String,
      name: map['name'] as String,
      primaryEmail: map['primary_email'] as String,
      contactName: map['contact_name'] as String?,
      ownerId: map['owner_id'] as String,
      stripeCustomerId: map['stripe_customer_id'] as String?,
      stripeCustomerName: map['stripe_customer_name'] as String?,
      subscription: _tryDecodeSubscription(subscriptionPayload),

      isActive: map['is_active'] as bool? ?? true,
      isSandbox: map['is_sandbox'] as bool? ?? false,

      createdAt: map['created_at'] is DateTime
          ? map['created_at'] as DateTime
          : DateTime.parse(map['created_at'].toString()),

      updatedAt: map['updated_at'] is DateTime
          ? map['updated_at'] as DateTime
          : DateTime.parse(map['updated_at'].toString()),
      sandboxAccount: sandboxPayload != null
          ? SandboxAccount.fromJson(sandboxPayload)
          : null,
    );
  }

  /// Build from ResultRow (Postgres)
  factory Tenant.fromRow(ResultRow row) =>
      Tenant.fromMap(row.toColumnMap().cast<String, dynamic>());

  /// Convert to Map (DB friendly)
  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'primary_email': primaryEmail,
    'contact_name': contactName,
    'owner_id': ownerId,
    'stripe_customer_id': stripeCustomerId,
    'stripe_customer_name': stripeCustomerName,
    'subscription': subscription?.toJson(),
    'is_active': isActive,
    'is_sandbox': isSandbox,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
    'sandbox_account': sandboxAccount?.toJson(),
  };

  /// JSON serialization
  Map<String, dynamic> toJson() => toMap();

  /// Build from JSON
  factory Tenant.fromJson(Map<String, dynamic> json) => Tenant.fromMap(json);

  /// ✅ CopyWith Method (Required for Service updates)
  Tenant copyWith({
    String? name,
    String? primaryEmail,
    String? contactName,
    String? ownerId,
    String? stripeCustomerId,
    String? stripeCustomerName,
    TenantSubscription? subscription,
    bool? isActive,
    bool? isSandbox,
    DateTime? updatedAt,
    SandboxAccount? sandboxAccount,
  }) {
    return Tenant(
      id: this.id, // ID cannot be changed
      name: name ?? this.name,
      primaryEmail: primaryEmail ?? this.primaryEmail,
      contactName: contactName ?? this.contactName,
      ownerId: ownerId ?? this.ownerId,
      stripeCustomerId: stripeCustomerId ?? this.stripeCustomerId,
      stripeCustomerName: stripeCustomerName ?? this.stripeCustomerName,
      subscription: subscription ?? this.subscription,
      isActive: isActive ?? this.isActive,
      isSandbox: isSandbox ?? this.isSandbox,
      createdAt: this.createdAt, // CreatedAt cannot be changed
      updatedAt: updatedAt ?? DateTime.now(),
      sandboxAccount: sandboxAccount ?? this.sandboxAccount,
    );
  }
}

Map<String, dynamic>? _decodeJsonObject(dynamic value) {
  if (value == null) {
    return null;
  }

  if (value is Map<String, dynamic>) {
    return value;
  }

  if (value is Map) {
    return Map<String, dynamic>.from(value);
  }

  if (value is String && value.trim().isNotEmpty) {
    final decoded = jsonDecode(value);
    if (decoded is Map<String, dynamic>) {
      return decoded;
    }
    if (decoded is Map) {
      return Map<String, dynamic>.from(decoded);
    }
  }

  return null;
}

TenantSubscription? _tryDecodeSubscription(Map<String, dynamic>? value) {
  if (value == null || value.isEmpty) {
    return null;
  }

  try {
    return TenantSubscription.fromJson(value);
  } on ArgumentError {
    // Legacy tenants may still have blank or partial subscription documents.
    // Treat these as missing so reads and webhook resolution do not crash.
    return null;
  }
}
