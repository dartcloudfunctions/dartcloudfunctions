class DcfAdminFeatureFlagDefinition {
  final String key;
  final String name;
  final String type;
  final Object defaultValue;
  final String description;
  final List<String> tags;

  const DcfAdminFeatureFlagDefinition({
    required this.key,
    required this.name,
    required this.type,
    required this.defaultValue,
    required this.description,
    required this.tags,
  });

  Map<String, dynamic> toJson() => {
    'key': key,
    'name': name,
    'type': type,
    'defaultValue': defaultValue,
    'description': description,
    'tags': tags,
  };
}

class DcfAdminFeatureFlagCatalog {
  static const definitions = <DcfAdminFeatureFlagDefinition>[
    DcfAdminFeatureFlagDefinition(
      key: 'limits.global.max_projects',
      name: 'Maximum Projects',
      type: 'number',
      defaultValue: -1,
      description:
          'Maximum projects a paid DartCloudFunctions tenant may create. -1 means unlimited.',
      tags: ['dartcloudfunctions', 'limits', 'projects'],
    ),
    DcfAdminFeatureFlagDefinition(
      key: 'limits.project.max_functions',
      name: 'Maximum Functions Per Project',
      type: 'number',
      defaultValue: -1,
      description:
          'Maximum functions a paid DartCloudFunctions project may contain. -1 means unlimited.',
      tags: ['dartcloudfunctions', 'limits', 'functions'],
    ),
    DcfAdminFeatureFlagDefinition(
      key: 'limits.project.max_default_functions',
      name: 'Maximum Default Functions Per Project',
      type: 'number',
      defaultValue: 1,
      description:
          'Maximum functions that may be marked as default in one project.',
      tags: ['dartcloudfunctions', 'limits', 'defaults'],
    ),
    DcfAdminFeatureFlagDefinition(
      key: 'features.compute.can_deploy',
      name: 'Compute Deployment Enabled',
      type: 'boolean',
      defaultValue: true,
      description:
          'Controls whether paid DartCloudFunctions tenants may deploy compute.',
      tags: ['dartcloudfunctions', 'compute', 'deployment'],
    ),
  ];

  static DcfAdminFeatureFlagDefinition? find(String key) {
    for (final definition in definitions) {
      if (definition.key == key) {
        return definition;
      }
    }
    return null;
  }

  static bool contains(String key) => find(key) != null;
}
