import 'package:pub_semver/pub_semver.dart';
import 'package:yaml/yaml.dart';

const String _missingSdkConstraintError =
    'pubspec.yaml is missing an environment.sdk constraint.';
const String _fallbackDeploymentSdkConstraint = '>=3.0.0 <4.0.0';

final class PubspecValidationResult {
  final bool isValid;
  final String? sdkConstraint;
  final String? error;

  const PubspecValidationResult._({
    required this.isValid,
    this.sdkConstraint,
    this.error,
  });

  const PubspecValidationResult.valid(String sdkConstraint)
    : this._(isValid: true, sdkConstraint: sdkConstraint);

  const PubspecValidationResult.invalid(String error)
    : this._(isValid: false, error: error);

  Map<String, dynamic> toJson() {
    return {
      'isValid': isValid,
      if (sdkConstraint != null) 'sdkConstraint': sdkConstraint,
      if (error != null) 'error': error,
    };
  }
}

PubspecValidationResult validatePubspecForDeployment(
  String content, {
  String? runtimeVersion,
  List<String> allowedRuntimeVersions = const [],
}) {
  if (content.trim().isEmpty) {
    return const PubspecValidationResult.invalid('pubspec.yaml is empty.');
  }

  final dynamic parsedYaml;
  try {
    parsedYaml = loadYaml(content);
  } on YamlException catch (error) {
    final span = error.span;
    final location = span == null
        ? ''
        : ' at line ${span.start.line + 1}, column ${span.start.column + 1}';
    final message = error.message.trim();
    return PubspecValidationResult.invalid(
      message.isEmpty
          ? 'pubspec.yaml is not valid YAML$location.'
          : 'pubspec.yaml is not valid YAML$location: $message',
    );
  } catch (_) {
    return const PubspecValidationResult.invalid(
      'pubspec.yaml is not valid YAML.',
    );
  }

  if (parsedYaml is! YamlMap) {
    return const PubspecValidationResult.invalid(
      'pubspec.yaml must contain a top-level YAML mapping.',
    );
  }

  final environment = parsedYaml['environment'];
  if (environment == null) {
    return const PubspecValidationResult.invalid(_missingSdkConstraintError);
  }
  if (environment is! YamlMap) {
    return const PubspecValidationResult.invalid(
      'pubspec.yaml has an invalid environment section; expected a YAML mapping.',
    );
  }

  final sdk = environment['sdk'];
  final sdkConstraint = sdk?.toString().trim() ?? '';
  if (sdkConstraint.isEmpty) {
    return const PubspecValidationResult.invalid(_missingSdkConstraintError);
  }

  final parsedConstraint = _parseConstraint(sdkConstraint);
  if (parsedConstraint == null) {
    return PubspecValidationResult.invalid(
      'pubspec.yaml has an invalid environment.sdk constraint: "$sdkConstraint".',
    );
  }

  final normalizedAllowedRuntimeVersions = allowedRuntimeVersions
      .map((version) => version.trim())
      .where((version) => version.isNotEmpty)
      .toSet()
      .toList(growable: false);

  if (normalizedAllowedRuntimeVersions.isNotEmpty) {
    final allowedConstraint = _allowedSdkConstraint(
      normalizedAllowedRuntimeVersions,
    );
    if (!allowedConstraint.allowsAll(parsedConstraint)) {
      return PubspecValidationResult.invalid(
        'pubspec.yaml environment.sdk must stay within the supported Dart runtime windows '
        '(${allowedSdkConstraintForRuntimeVersions(normalizedAllowedRuntimeVersions)}). '
        'Found "$sdkConstraint".',
      );
    }
  }

  final parsedRuntimeVersion = _parseRuntimeVersion(runtimeVersion);
  if (parsedRuntimeVersion != null &&
      !parsedConstraint.allows(parsedRuntimeVersion)) {
    return PubspecValidationResult.invalid(
      'pubspec.yaml environment.sdk "$sdkConstraint" does not allow the selected '
      'Dart runtime $runtimeVersion.',
    );
  }

  return PubspecValidationResult.valid(sdkConstraint);
}

bool pubspecHasSdkConstraint(
  String content, {
  String? runtimeVersion,
  List<String> allowedRuntimeVersions = const [],
}) {
  return validatePubspecForDeployment(
    content,
    runtimeVersion: runtimeVersion,
    allowedRuntimeVersions: allowedRuntimeVersions,
  ).isValid;
}

String defaultSdkConstraintForRuntimeVersion(String? runtimeVersion) {
  final normalized = runtimeVersion?.trim() ?? '';
  final match = RegExp(r'^(\d+)\.(\d+)(?:\.(\d+))?$').firstMatch(normalized);
  if (match == null) {
    return _fallbackDeploymentSdkConstraint;
  }

  final major = int.parse(match.group(1)!);
  final minor = int.parse(match.group(2)!);
  final patch = int.parse(match.group(3) ?? '0');

  return '>=$major.$minor.$patch <$major.${minor + 1}.0';
}

String dartImageTagForRuntimeVersion(String? runtimeVersion) {
  final normalized = runtimeVersion?.trim() ?? '';
  final match = RegExp(r'^(\d+)\.(\d+)(?:\.(\d+))?$').firstMatch(normalized);
  if (match == null) {
    return '';
  }

  return '${match.group(1)}.${match.group(2)}';
}

String normalizeDockerfileForRuntime(String content, {String? runtimeVersion}) {
  final dartImageTag = dartImageTagForRuntimeVersion(runtimeVersion);
  if (dartImageTag.isEmpty) {
    return content;
  }

  final stableDartBaseImage = RegExp(
    r'^(\s*FROM\s+dart:)stable(\b.*)$',
    multiLine: true,
    caseSensitive: false,
  );
  return content.replaceFirstMapped(stableDartBaseImage, (match) {
    return '${match.group(1)}$dartImageTag${match.group(2)}';
  });
}

String allowedSdkConstraintForRuntimeVersions(
  Iterable<String> runtimeVersions,
) {
  final normalized = runtimeVersions
      .map((version) => version.trim())
      .where((version) => version.isNotEmpty)
      .toSet()
      .toList(growable: false);
  if (normalized.isEmpty) {
    return _fallbackDeploymentSdkConstraint;
  }

  return _allowedSdkConstraint(normalized).toString();
}

String normalizePubspecForDeployment(String content, {String? runtimeVersion}) {
  final validation = validatePubspecForDeployment(content);
  if (validation.isValid || validation.error != _missingSdkConstraintError) {
    return content;
  }

  final dynamic parsedYaml;
  try {
    parsedYaml = loadYaml(content);
  } catch (_) {
    return content;
  }

  if (parsedYaml is! YamlMap) {
    return content;
  }

  final sdkConstraint = defaultSdkConstraintForRuntimeVersion(runtimeVersion);
  final environment = parsedYaml['environment'];
  final normalized = switch (environment) {
    null => _insertMissingEnvironmentSection(content, sdkConstraint),
    YamlMap _ => _insertSdkIntoEnvironmentBlock(content, sdkConstraint),
    _ => content,
  };

  if (normalized == content) {
    return content;
  }

  return validatePubspecForDeployment(normalized).isValid
      ? normalized
      : content;
}

VersionConstraint? _parseConstraint(String sdkConstraint) {
  try {
    return VersionConstraint.parse(sdkConstraint);
  } catch (_) {
    return null;
  }
}

Version? _parseRuntimeVersion(String? runtimeVersion) {
  final normalized = runtimeVersion?.trim() ?? '';
  if (normalized.isEmpty) {
    return null;
  }

  try {
    return Version.parse(normalized);
  } catch (_) {
    return null;
  }
}

VersionConstraint _allowedSdkConstraint(List<String> runtimeVersions) {
  final constraints = runtimeVersions
      .map(_sdkConstraintForRuntime)
      .whereType<VersionConstraint>()
      .toList(growable: false);
  if (constraints.isEmpty) {
    return VersionConstraint.parse(_fallbackDeploymentSdkConstraint);
  }
  if (constraints.length == 1) {
    return constraints.first;
  }
  return VersionConstraint.unionOf(constraints);
}

VersionConstraint? _sdkConstraintForRuntime(String runtimeVersion) {
  final match = RegExp(
    r'^(\d+)\.(\d+)(?:\.(\d+))?$',
  ).firstMatch(runtimeVersion);
  if (match == null) {
    return null;
  }

  final major = int.parse(match.group(1)!);
  final minor = int.parse(match.group(2)!);
  final patch = int.parse(match.group(3) ?? '0');

  return VersionRange(
    min: Version(major, minor, patch),
    includeMin: true,
    max: Version(major, minor + 1, 0),
  );
}

String _insertSdkIntoEnvironmentBlock(String content, String sdkConstraint) {
  final newline = content.contains('\r\n') ? '\r\n' : '\n';
  final pattern = RegExp(r'^environment:\s*$', multiLine: true);
  if (!pattern.hasMatch(content)) {
    return content;
  }

  return content.replaceFirst(
    pattern,
    'environment:$newline  sdk: "$sdkConstraint"',
  );
}

String _insertMissingEnvironmentSection(String content, String sdkConstraint) {
  final newline = content.contains('\r\n') ? '\r\n' : '\n';
  final environmentBlock =
      'environment:$newline  sdk: "$sdkConstraint"$newline';
  final dependencyPattern = RegExp(
    r'^(dependencies|dev_dependencies|dependency_overrides|flutter):',
    multiLine: true,
  );
  final match = dependencyPattern.firstMatch(content);
  if (match != null) {
    return '${content.substring(0, match.start)}$environmentBlock'
        '${content.substring(match.start)}';
  }

  final trimmed = content.trimRight();
  if (trimmed.isEmpty) {
    return '$environmentBlock$newline';
  }

  return '$trimmed$newline$environmentBlock';
}
