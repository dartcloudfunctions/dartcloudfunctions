import 'package:dartcloudfunctions_core/entities/dart_runtime_version.dart';
import 'package:dartcloudfunctions_core/repository.dart';

class RuntimeVersionOption {
  final String version;
  final String name;
  final String label;
  final String status;
  final String supportPhase;
  final bool isDefault;
  final bool isSelectable;
  final bool isDeployable;
  final bool isExecutable;
  final String notes;
  final DateTime? releasedAt;
  final DateTime? deprecationAnnouncedAt;
  final DateTime? blockNewDeploysAfter;
  final DateTime? disableExecutionAfter;
  final int? daysUntilDeployBlock;
  final int? daysUntilExecutionDisable;
  final String? deployNotice;

  const RuntimeVersionOption({
    required this.version,
    required this.name,
    required this.label,
    required this.status,
    required this.supportPhase,
    required this.isDefault,
    required this.isSelectable,
    required this.isDeployable,
    required this.isExecutable,
    required this.notes,
    this.releasedAt,
    this.deprecationAnnouncedAt,
    this.blockNewDeploysAfter,
    this.disableExecutionAfter,
    this.daysUntilDeployBlock,
    this.daysUntilExecutionDisable,
    this.deployNotice,
  });

  RuntimeVersionOption copyWith({
    String? version,
    String? name,
    String? label,
    String? status,
    String? supportPhase,
    bool? isDefault,
    bool? isSelectable,
    bool? isDeployable,
    bool? isExecutable,
    String? notes,
    DateTime? releasedAt,
    DateTime? deprecationAnnouncedAt,
    DateTime? blockNewDeploysAfter,
    DateTime? disableExecutionAfter,
    int? daysUntilDeployBlock,
    int? daysUntilExecutionDisable,
    String? deployNotice,
  }) {
    return RuntimeVersionOption(
      version: version ?? this.version,
      name: name ?? this.name,
      label: label ?? this.label,
      status: status ?? this.status,
      supportPhase: supportPhase ?? this.supportPhase,
      isDefault: isDefault ?? this.isDefault,
      isSelectable: isSelectable ?? this.isSelectable,
      isDeployable: isDeployable ?? this.isDeployable,
      isExecutable: isExecutable ?? this.isExecutable,
      notes: notes ?? this.notes,
      releasedAt: releasedAt ?? this.releasedAt,
      deprecationAnnouncedAt:
          deprecationAnnouncedAt ?? this.deprecationAnnouncedAt,
      blockNewDeploysAfter:
          blockNewDeploysAfter ?? this.blockNewDeploysAfter,
      disableExecutionAfter:
          disableExecutionAfter ?? this.disableExecutionAfter,
      daysUntilDeployBlock: daysUntilDeployBlock ?? this.daysUntilDeployBlock,
      daysUntilExecutionDisable:
          daysUntilExecutionDisable ?? this.daysUntilExecutionDisable,
      deployNotice: deployNotice ?? this.deployNotice,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': version,
    'name': name,
    'version': version,
    'label': label,
    'status': status,
    'supportPhase': supportPhase,
    'isDefault': isDefault,
    'selectable': isSelectable,
    'deployable': isDeployable,
    'executable': isExecutable,
    'notes': notes,
    'releasedAt': releasedAt?.toUtc().toIso8601String(),
    'deprecationAnnouncedAt': deprecationAnnouncedAt?.toUtc().toIso8601String(),
    'blockNewDeploysAfter': blockNewDeploysAfter?.toUtc().toIso8601String(),
    'disableExecutionAfter': disableExecutionAfter?.toUtc().toIso8601String(),
    'daysUntilDeployBlock': daysUntilDeployBlock,
    'daysUntilExecutionDisable': daysUntilExecutionDisable,
    if (deployNotice != null) 'deployNotice': deployNotice,
  };
}

class RuntimeVersionCatalog {
  final String defaultVersion;
  final List<RuntimeVersionOption> supported;
  final List<RuntimeVersionOption> deprecating;
  final List<RuntimeVersionOption> disabled;

  const RuntimeVersionCatalog({
    required this.defaultVersion,
    required this.supported,
    required this.deprecating,
    required this.disabled,
  });

  List<RuntimeVersionOption> get all => [
    ...supported,
    ...deprecating,
    ...disabled,
  ];

  List<String> get selectableVersions => [
    for (final option in supported)
      if (option.isSelectable) option.version,
  ];

  List<String> get deployableVersions => [
    for (final option in all)
      if (option.isDeployable) option.version,
  ];

  RuntimeVersionOption? optionFor(String version) {
    final normalized = version.trim();
    for (final option in all) {
      if (option.version == normalized) {
        return option;
      }
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
    'default': defaultVersion,
    'latest': supported.isNotEmpty ? supported.first.version : defaultVersion,
    'previous': supported.length > 1 ? supported[1].version : null,
    'supported': supported.map((option) => option.toJson()).toList(),
    'deprecating': deprecating.map((option) => option.toJson()).toList(),
    'disabled': disabled.map((option) => option.toJson()).toList(),
    'selectable': selectableVersions,
    'deployable': deployableVersions,
    'count': supported.length,
  };
}

class RuntimeDeploymentDecision {
  final String version;
  final RuntimeVersionOption option;
  final List<String> warnings;

  const RuntimeDeploymentDecision({
    required this.version,
    required this.option,
    required this.warnings,
  });
}

class RuntimeVersionService {
  final DartRuntimeRepository _runtimeRepository;
  final DateTime Function() _now;

  RuntimeVersionService(
    this._runtimeRepository, {
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  Future<RuntimeVersionCatalog> getCatalog() async {
    final now = _now().toUtc();
    final runtimes = await _loadRuntimeEntities();
    final catalog = _buildCatalog(runtimes, now);
    if (catalog.supported.length < 2) {
      return _buildCatalog(_fallbackRuntimes, now);
    }
    return catalog;
  }

  Future<List<Map<String, dynamic>>> getAllOptions() async {
    final catalog = await getCatalog();
    return [
      ...catalog.supported,
      ...catalog.deprecating,
      ...catalog.disabled,
    ].map((option) => option.toJson()).toList(growable: false);
  }

  Future<String> resolveRuntime(String? requestedRuntime) {
    return resolveRuntimeSelection(requestedRuntime);
  }

  Future<String> resolveRuntimeSelection(String? requestedRuntime) async {
    final catalog = await getCatalog();
    final normalized = requestedRuntime?.trim() ?? '';
    if (normalized.isEmpty) {
      return catalog.defaultVersion;
    }

    if (!catalog.selectableVersions.contains(normalized)) {
      throw ArgumentError(
        'Unsupported Dart runtime "$normalized". '
        'Allowed runtime selections: ${catalog.selectableVersions.join(', ')}.',
      );
    }

    return normalized;
  }

  Future<String> resolveStoredRuntime(String? requestedRuntime) async {
    final catalog = await getCatalog();
    final normalized = requestedRuntime?.trim() ?? '';
    if (normalized.isEmpty) {
      return catalog.defaultVersion;
    }

    final option = catalog.optionFor(normalized);
    if (option == null) {
      throw ArgumentError(
        'Unknown Dart runtime "$normalized". '
        'Known runtimes: ${catalog.all.map((item) => item.version).join(', ')}.',
      );
    }
    if (!option.isExecutable) {
      throw ArgumentError(
        'Dart runtime "$normalized" is disabled and can no longer execute.',
      );
    }

    return normalized;
  }

  Future<RuntimeDeploymentDecision> resolveRuntimeForDeployment(
    String? requestedRuntime,
  ) async {
    final version = await resolveStoredRuntime(requestedRuntime);
    final catalog = await getCatalog();
    final option = catalog.optionFor(version);
    if (option == null) {
      throw ArgumentError('Unknown Dart runtime "$version".');
    }
    if (!option.isDeployable) {
      throw ArgumentError(_deployBlockedMessage(option));
    }

    final warnings = <String>[];
    if (option.deployNotice != null) {
      warnings.add(option.deployNotice!);
    }

    return RuntimeDeploymentDecision(
      version: version,
      option: option,
      warnings: warnings,
    );
  }

  Future<List<String>> getDeployableRuntimeVersions() async {
    final catalog = await getCatalog();
    return catalog.deployableVersions;
  }

  Future<List<DartRuntimeVersion>> _loadRuntimeEntities() async {
    try {
      final runtimes = await _runtimeRepository.getAll();
      if (runtimes.isEmpty) {
        return _fallbackRuntimes;
      }
      return runtimes;
    } catch (_) {
      return _fallbackRuntimes;
    }
  }

  RuntimeVersionCatalog _buildCatalog(
    List<DartRuntimeVersion> runtimes,
    DateTime now,
  ) {
    final sorted = [...runtimes]..sort(
      (left, right) => _compareVersions(right.version, left.version),
    );

    final supported = <RuntimeVersionOption>[];
    final deprecating = <RuntimeVersionOption>[];
    final disabled = <RuntimeVersionOption>[];

    for (final runtime in sorted) {
      final option = _toOption(runtime, now);
      switch (option.supportPhase) {
        case 'supported':
          supported.add(option);
          break;
        case 'deprecating':
          deprecating.add(option);
          break;
        default:
          disabled.add(option);
          break;
      }
    }

    final selectableSupported = supported
        .where((option) => option.isSelectable)
        .toList(growable: false);
    final trimmedSupported = selectableSupported.take(2).toList(growable: false);
    final fallbackDefault = trimmedSupported.isNotEmpty
        ? trimmedSupported.first
        : supported.isNotEmpty
        ? supported.first
        : deprecating.isNotEmpty
        ? deprecating.first
        : disabled.first;
    final defaultRuntime = trimmedSupported.firstWhere(
      (option) => option.isDefault,
      orElse: () => fallbackDefault,
    );
    final normalizedSupported = trimmedSupported
        .map(
          (option) => option.version == defaultRuntime.version
              ? option.copyWith(
                  isDefault: true,
                  label: 'default',
                  name: 'Default (${option.version})',
                )
              : option.copyWith(isDefault: false),
        )
        .toList(growable: false);

    return RuntimeVersionCatalog(
      defaultVersion: defaultRuntime.version,
      supported: normalizedSupported,
      deprecating: deprecating,
      disabled: disabled,
    );
  }

  RuntimeVersionOption _toOption(DartRuntimeVersion runtime, DateTime now) {
    final releasedAt = _normalizeDate(runtime.releasedAt);
    final deprecationAnnouncedAt = _normalizeDate(
      runtime.deprecationAnnouncedAt,
    );
    final blockNewDeploysAfter = _normalizeDate(runtime.blockNewDeploysAfter);
    final disableExecutionAfter = _normalizeDate(runtime.disableExecutionAfter);
    final rawStatus = runtime.status.trim().toLowerCase();
    final isDisabledByDate =
        disableExecutionAfter != null && !disableExecutionAfter.isAfter(now);
    final isDeployBlockedByDate =
        blockNewDeploysAfter != null && !blockNewDeploysAfter.isAfter(now);

    final status = switch (rawStatus) {
      'disabled' => 'disabled',
      'deprecating' => isDisabledByDate ? 'disabled' : 'deprecating',
      _ => deprecationAnnouncedAt != null
          ? (isDisabledByDate ? 'disabled' : 'deprecating')
          : 'active',
    };

    final supportPhase = switch (status) {
      'active' => 'supported',
      'deprecating' => 'deprecating',
      _ => 'disabled',
    };

    final isSelectable = supportPhase == 'supported' && runtime.isSelectable;
    final isDeployable = switch (supportPhase) {
      'supported' => isSelectable,
      'deprecating' => !isDeployBlockedByDate && !isDisabledByDate,
      _ => false,
    };
    final isExecutable = supportPhase != 'disabled';
    final label = _labelFor(runtime, supportPhase);
    final daysUntilDeployBlock = _daysUntil(blockNewDeploysAfter, now);
    final daysUntilExecutionDisable = _daysUntil(disableExecutionAfter, now);

    return RuntimeVersionOption(
      version: runtime.version,
      name: '${_titleCase(label)} (${runtime.version})',
      label: label,
      status: status,
      supportPhase: supportPhase,
      isDefault: runtime.isDefault && supportPhase == 'supported',
      isSelectable: isSelectable,
      isDeployable: isDeployable,
      isExecutable: isExecutable,
      notes: runtime.notes,
      releasedAt: releasedAt,
      deprecationAnnouncedAt: deprecationAnnouncedAt,
      blockNewDeploysAfter: blockNewDeploysAfter,
      disableExecutionAfter: disableExecutionAfter,
      daysUntilDeployBlock: daysUntilDeployBlock,
      daysUntilExecutionDisable: daysUntilExecutionDisable,
      deployNotice: _buildDeployNotice(
        version: runtime.version,
        supportPhase: supportPhase,
        daysUntilExecutionDisable: daysUntilExecutionDisable,
      ),
    );
  }

  DateTime? _normalizeDate(DateTime? value) => value?.toUtc();

  int? _daysUntil(DateTime? deadline, DateTime now) {
    if (deadline == null) {
      return null;
    }
    final seconds = deadline.difference(now).inSeconds;
    if (seconds <= 0) {
      return 0;
    }
    return (seconds / Duration.secondsPerDay).ceil();
  }

  String _labelFor(DartRuntimeVersion runtime, String supportPhase) {
    if (supportPhase == 'supported' && runtime.isDefault) {
      return 'default';
    }
    return supportPhase;
  }

  String _titleCase(String value) {
    if (value.isEmpty) {
      return value;
    }
    return '${value[0].toUpperCase()}${value.substring(1)}';
  }

  String? _buildDeployNotice({
    required String version,
    required String supportPhase,
    required int? daysUntilExecutionDisable,
  }) {
    if (supportPhase != 'deprecating' || daysUntilExecutionDisable == null) {
      return null;
    }
    if (daysUntilExecutionDisable <= 0) {
      return 'Dart runtime "$version" reaches EOL today.';
    }
    final dayLabel = daysUntilExecutionDisable == 1 ? 'day' : 'days';
    return 'Dart runtime "$version" is deprecated and reaches EOL in '
        '$daysUntilExecutionDisable $dayLabel.';
  }

  String _deployBlockedMessage(RuntimeVersionOption option) {
    if (option.supportPhase == 'disabled') {
      return 'Dart runtime "${option.version}" is disabled and can no longer be deployed.';
    }
    final days = option.daysUntilExecutionDisable;
    if (days == null || days <= 0) {
      return 'Dart runtime "${option.version}" is no longer deployable and has reached EOL.';
    }
    final dayLabel = days == 1 ? 'day' : 'days';
    return 'Dart runtime "${option.version}" is no longer deployable. '
        'Execution is only allowed for existing revisions for another $days $dayLabel.';
  }

  int _compareVersions(String left, String right) {
    final leftParts = _parseVersion(left);
    final rightParts = _parseVersion(right);
    final maxLength = leftParts.length > rightParts.length
        ? leftParts.length
        : rightParts.length;

    for (var index = 0; index < maxLength; index++) {
      final leftValue = index < leftParts.length ? leftParts[index] : 0;
      final rightValue = index < rightParts.length ? rightParts[index] : 0;
      final comparison = leftValue.compareTo(rightValue);
      if (comparison != 0) {
        return comparison;
      }
    }

    return 0;
  }

  List<int> _parseVersion(String version) {
    return version
        .split('.')
        .map((part) => int.tryParse(part.trim()) ?? 0)
        .toList(growable: false);
  }

  static final List<DartRuntimeVersion> _fallbackRuntimes = [
    DartRuntimeVersion(
      id: 1,
      version: '3.12.2',
      status: 'active',
      isDefault: true,
      isSelectable: true,
      notes: 'Current default Dart runtime.',
      releasedAt: DateTime.utc(2026, 6, 9),
    ),
    DartRuntimeVersion(
      id: 2,
      version: '3.11.0',
      status: 'active',
      isDefault: false,
      isSelectable: true,
      notes: 'Previous supported Dart runtime.',
      releasedAt: DateTime.utc(2025, 9, 1),
    ),
    DartRuntimeVersion(
      id: 3,
      version: '3.9.0',
      status: 'disabled',
      isDefault: false,
      isSelectable: false,
      notes: 'Runtime retired after the 90-day deprecation window.',
      releasedAt: DateTime.utc(2025, 3, 1),
      deprecationAnnouncedAt: DateTime.utc(2026, 1, 15),
      blockNewDeploysAfter: DateTime.utc(2026, 3, 15),
      disableExecutionAfter: DateTime.utc(2026, 4, 14),
    ),
  ];
}
