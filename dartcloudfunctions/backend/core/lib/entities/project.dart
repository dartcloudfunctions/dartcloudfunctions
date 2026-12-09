class ProjectModel {
  final String id;
  final String organizationName;
  final String projectName;
  final bool isDefault;
  final DateTime createdAt;
  final DateTime updatedAt;

  ProjectModel({
    required this.id,
    required this.organizationName,
    required this.projectName,
    required this.isDefault,
    required this.createdAt,
    required this.updatedAt,
  });

  factory ProjectModel.fromJson(Map<String, dynamic> json) {
    return ProjectModel(
      id: json['id'] ?? '',
      organizationName: json['organization_name'] ?? '',
      projectName: json['project_name'] ?? '',
      isDefault: json['is_default'] ?? false,
      createdAt: DateTime.parse(json['created_at'].toString()),
      updatedAt: DateTime.parse(json['updated_at'].toString()),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'organization_name': organizationName,
      'project_name': projectName,
      'is_default': isDefault,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
    };
  }
}

enum ProjectDeletionOutcome {
  deleted,
  notFound,
  blockedByFunctions,
  integrationConfirmationRequired,
}

class ProjectDeletionResult {
  final ProjectDeletionOutcome outcome;
  final int functionCount;
  final int integrationCount;
  final List<String> integrationProviders;
  final int deletedIntegrationCount;
  final int deletedDeploymentCount;
  final int deletedOAuthClientCount;

  const ProjectDeletionResult({
    required this.outcome,
    this.functionCount = 0,
    this.integrationCount = 0,
    this.integrationProviders = const [],
    this.deletedIntegrationCount = 0,
    this.deletedDeploymentCount = 0,
    this.deletedOAuthClientCount = 0,
  });
}
