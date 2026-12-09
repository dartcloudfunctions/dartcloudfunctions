import 'dart:convert';

class DartRuntimeVersion {
  final int id;
  final String version;
  final String status;
  final bool isDefault;
  final bool isSelectable;
  final String notes;
  final DateTime? releasedAt;
  final DateTime? deprecationAnnouncedAt;
  final DateTime? blockNewDeploysAfter;
  final DateTime? disableExecutionAfter;

  DartRuntimeVersion({
    required this.id,
    required this.version,
    required this.status,
    required this.isDefault,
    required this.isSelectable,
    required this.notes,
    this.releasedAt,
    this.deprecationAnnouncedAt,
    this.blockNewDeploysAfter,
    this.disableExecutionAfter,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'version': version,
      'status': status,
      'is_default': isDefault,
      'is_selectable': isSelectable,
      'notes': notes,
      'released_at': releasedAt?.toUtc().toIso8601String(),
      'deprecation_announced_at': deprecationAnnouncedAt?.toUtc().toIso8601String(),
      'block_new_deploys_after': blockNewDeploysAfter?.toUtc().toIso8601String(),
      'disable_execution_after': disableExecutionAfter?.toUtc().toIso8601String(),
    };
  }

  String toJson() => jsonEncode(toMap());
}
