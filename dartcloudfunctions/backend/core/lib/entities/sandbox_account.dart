// Updated sandbox_account.dart with copyWith method

class SandboxAccount {
  final bool isSandbox;
  final DateTime lastSeededAt;
  final DateTime trialStartedAt;
  final DateTime trialEndsAt;
  final DateTime? purgeAt;
  final List<int> reminderDaysSent;
  final bool showSandboxIndicators;
  final SandboxAutoReset? autoReset;

  const SandboxAccount({
    required this.isSandbox,
    required this.lastSeededAt,
    required this.trialStartedAt,
    required this.trialEndsAt,
    this.purgeAt,
    this.reminderDaysSent = const <int>[],
    this.showSandboxIndicators = true,
    this.autoReset,
  });

  factory SandboxAccount.fromJson(Map<String, dynamic> json) {
    final rawReminderDays = json['reminderDaysSent'];
    final reminderDaysSent = rawReminderDays is List
        ? rawReminderDays
              .map((value) => int.tryParse(value.toString()))
              .whereType<int>()
              .toList()
        : const <int>[];

    return SandboxAccount(
      isSandbox: json['isSandbox'] as bool,
      lastSeededAt: DateTime.parse(json['lastSeededAt']),
      trialStartedAt: DateTime.parse(json['trialStartedAt']),
      trialEndsAt: DateTime.parse(json['trialEndsAt']),
      purgeAt: json['purgeAt'] == null ? null : DateTime.parse(json['purgeAt']),
      reminderDaysSent: reminderDaysSent,
      showSandboxIndicators: json['showSandboxIndicators'] ?? true,
      autoReset: json['autoReset'] != null
          ? SandboxAutoReset.fromJson(json['autoReset'])
          : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'isSandbox': isSandbox,
      'lastSeededAt': lastSeededAt.toIso8601String(),
      'trialStartedAt': trialStartedAt.toIso8601String(),
      'trialEndsAt': trialEndsAt.toIso8601String(),
      'purgeAt': purgeAt?.toIso8601String(),
      'reminderDaysSent': reminderDaysSent,
      'showSandboxIndicators': showSandboxIndicators,
      if (autoReset != null) 'autoReset': autoReset!.toJson(),
    };
  }

  // ✅ ADD THIS: copyWith method for testing
  SandboxAccount copyWith({
    bool? isSandbox,
    DateTime? lastSeededAt,
    DateTime? trialStartedAt,
    DateTime? trialEndsAt,
    DateTime? purgeAt,
    List<int>? reminderDaysSent,
    bool? showSandboxIndicators,
    SandboxAutoReset? autoReset,
  }) {
    return SandboxAccount(
      isSandbox: isSandbox ?? this.isSandbox,
      lastSeededAt: lastSeededAt ?? this.lastSeededAt,
      trialStartedAt: trialStartedAt ?? this.trialStartedAt,
      trialEndsAt: trialEndsAt ?? this.trialEndsAt,
      purgeAt: purgeAt ?? this.purgeAt,
      reminderDaysSent: reminderDaysSent ?? this.reminderDaysSent,
      showSandboxIndicators:
          showSandboxIndicators ?? this.showSandboxIndicators,
      autoReset: autoReset ?? this.autoReset,
    );
  }

  bool isTrialExpiredAt(DateTime at) => !trialEndsAt.isAfter(at.toUtc());

  bool isPurgeDueAt(DateTime at) {
    final effectivePurgeAt = purgeAt;
    if (effectivePurgeAt == null) {
      return isTrialExpiredAt(at);
    }
    return !effectivePurgeAt.isAfter(at.toUtc());
  }

  bool isInGracePeriodAt(DateTime at) {
    final effectivePurgeAt = purgeAt;
    if (!isTrialExpiredAt(at)) {
      return false;
    }
    if (effectivePurgeAt == null) {
      return false;
    }
    return effectivePurgeAt.isAfter(at.toUtc());
  }
}

class SandboxAutoReset {
  final bool enabled;
  final int intervalDays;
  final DateTime nextReset;

  const SandboxAutoReset({
    required this.enabled,
    required this.intervalDays,
    required this.nextReset,
  });

  factory SandboxAutoReset.fromJson(Map<String, dynamic> json) {
    return SandboxAutoReset(
      enabled: json['enabled'] ?? false,
      intervalDays: json['intervalDays'] ?? 7,
      nextReset: DateTime.parse(json['nextReset']),
    );
  }

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'intervalDays': intervalDays,
    'nextReset': nextReset.toIso8601String(),
  };
}
