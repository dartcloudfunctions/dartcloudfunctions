class FunctionModel {
  final String id;
  final String projectId;
  final String tenantId;
  final String name;
  final String description;
  final String lastChangeBy;
  final String accessManagement;
  final String codeFile;
  final String pubspecYamlFile;
  final String dockerFile;
  final String status;
  final String? endpoint;
  final String? triggerType;
  final String? runtime;
  final String? latestDeploymentId;
  final String? latestDeploymentStatus;
  final String? latestDeploymentProvider;
  final String? latestDeploymentHostingModel;
  final String? latestDeploymentEndpoint;
  final DateTime? latestDeploymentCreatedAt;
  final DateTime? latestDeploymentUpdatedAt;
  final bool isDefault;
  final DateTime createdAt;
  final DateTime updatedAt;

  FunctionModel({
    required this.id,
    required this.projectId,
    required this.tenantId,
    required this.name,
    required this.description,
    required this.lastChangeBy,
    required this.accessManagement,
    required this.codeFile,
    required this.pubspecYamlFile,
    required this.dockerFile,
    required this.status,
    this.endpoint,
    this.triggerType,
    this.runtime,
    this.latestDeploymentId,
    this.latestDeploymentStatus,
    this.latestDeploymentProvider,
    this.latestDeploymentHostingModel,
    this.latestDeploymentEndpoint,
    this.latestDeploymentCreatedAt,
    this.latestDeploymentUpdatedAt,
    this.isDefault = false,
    required this.createdAt,
    required this.updatedAt,
  });

  factory FunctionModel.fromJson(Map<String, dynamic> json) {
    return FunctionModel(
      id: json['id'],
      projectId: json['project_id'],
      tenantId: json['tenant_id'] ?? '',
      name: json['name'],
      description: json['description'] ?? '',
      lastChangeBy: json['last_change_by'] ?? 'unknown',
      accessManagement: json['access_management'] ?? '',
      codeFile: json['code_file'] ?? '',
      pubspecYamlFile: json['pubspec_yaml'] ?? '',
      dockerFile: json['docker_file'] ?? '',
      status: json['status'],
      endpoint: json['endpoint'],
      triggerType: json['trigger_type'],
      runtime: json['runtime'],
      latestDeploymentId: json['latest_deployment_id']?.toString(),
      latestDeploymentStatus: json['latest_deployment_status']?.toString(),
      latestDeploymentProvider: json['latest_deployment_provider']?.toString(),
      latestDeploymentHostingModel: _normalizeHostingModel(
        provider: json['latest_deployment_provider']?.toString(),
        hostingModel: json['latest_deployment_hosting_model']?.toString(),
      ),
      latestDeploymentEndpoint: json['latest_deployment_endpoint']?.toString(),
      latestDeploymentCreatedAt: _readOptionalDateTime(
        json['latest_deployment_created_at'],
      ),
      latestDeploymentUpdatedAt: _readOptionalDateTime(
        json['latest_deployment_updated_at'],
      ),
      isDefault: json['is_default'] as bool? ?? false,
      createdAt: json['created_at'] is String
          ? DateTime.parse(json['created_at'])
          : (json['created_at'] as DateTime? ?? DateTime.now()),
      updatedAt: json['updated_at'] is String
          ? DateTime.parse(json['updated_at'])
          : (json['updated_at'] as DateTime? ?? DateTime.now()),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'project_id': projectId,
      'tenant_id': tenantId,
      'name': name,
      'description': description,
      'last_change_by': lastChangeBy,
      'access_management': accessManagement,
      'code_file': codeFile,
      'pubspec_yaml': pubspecYamlFile,
      'docker_file': dockerFile,
      'status': status,
      'endpoint': endpoint,
      'trigger_type': triggerType,
      'runtime': runtime,
      'latest_deployment_id': latestDeploymentId,
      'latest_deployment_status': latestDeploymentStatus,
      'latest_deployment_provider': latestDeploymentProvider,
      'latest_deployment_hosting_model': _normalizeHostingModel(
        provider: latestDeploymentProvider,
        hostingModel: latestDeploymentHostingModel,
      ),
      'latest_deployment_endpoint': latestDeploymentEndpoint,
      'latest_deployment_created_at': latestDeploymentCreatedAt
          ?.toIso8601String(),
      'latest_deployment_updated_at': latestDeploymentUpdatedAt
          ?.toIso8601String(),
      'is_default': isDefault,
      'latest_deployment': _latestDeploymentJson(),
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
    };
  }

  Map<String, dynamic>? _latestDeploymentJson() {
    if (latestDeploymentId == null &&
        latestDeploymentStatus == null &&
        latestDeploymentProvider == null &&
        latestDeploymentHostingModel == null &&
        latestDeploymentEndpoint == null &&
        latestDeploymentCreatedAt == null &&
        latestDeploymentUpdatedAt == null) {
      return null;
    }

    return {
      'id': latestDeploymentId,
      'status': latestDeploymentStatus,
      'provider': latestDeploymentProvider,
      'hosting_model': _normalizeHostingModel(
        provider: latestDeploymentProvider,
        hostingModel: latestDeploymentHostingModel,
      ),
      'endpoint': latestDeploymentEndpoint,
      'created_at': latestDeploymentCreatedAt?.toIso8601String(),
      'updated_at': latestDeploymentUpdatedAt?.toIso8601String(),
    };
  }

  static DateTime? _readOptionalDateTime(dynamic value) {
    if (value == null) {
      return null;
    }
    if (value is String && value.isNotEmpty) {
      return DateTime.parse(value);
    }
    return value as DateTime?;
  }

  static String? _normalizeHostingModel({
    required String? provider,
    required String? hostingModel,
  }) {
    final normalized = hostingModel?.trim();
    if (normalized == null || normalized.isEmpty) {
      return normalized;
    }
    if (provider?.trim().toLowerCase() == 'azure' &&
        normalized.toLowerCase() == 'aca_functionapp') {
      return 'app_service_container';
    }
    return normalized;
  }
}
