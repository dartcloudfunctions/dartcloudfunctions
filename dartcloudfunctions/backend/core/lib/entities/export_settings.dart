// lib/entities/export_settings.dart

enum ExportFormat { csv, json }

enum BackupFrequency { daily, weekly, monthly }

class ExportSettings {
  final bool includeFunctions;
  final bool includeUsers;
  final bool includeSdkSettings;
  final ExportFormat format;
  final BackupFrequency frequency;

  ExportSettings({
    required this.includeFunctions,
    required this.includeUsers,
    required this.includeSdkSettings,
    required this.format,
    required this.frequency,
  });

  factory ExportSettings.fromJson(Map<String, dynamic> json) {
    return ExportSettings(
      includeFunctions: json['include_functions'] ?? false,
      includeUsers: json['include_users'] ?? false,
      includeSdkSettings: json['include_sdk_settings'] ?? false,
      format: ExportFormat.values.firstWhere(
        (e) =>
            e.name.toUpperCase() ==
            (json['format'] ?? 'CSV').toString().toUpperCase(),
        orElse: () => ExportFormat.csv,
      ),
      frequency: BackupFrequency.values.firstWhere(
        (e) =>
            e.name.toUpperCase() ==
            (json['frequency'] ?? 'WEEKLY').toString().toUpperCase(),
        orElse: () => BackupFrequency.weekly,
      ),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'include_functions': includeFunctions,
      'include_users': includeUsers,
      'include_sdk_settings': includeSdkSettings,
      'format': format.name.toUpperCase(),
      'frequency': frequency.name.toUpperCase(),
    };
  }
}
