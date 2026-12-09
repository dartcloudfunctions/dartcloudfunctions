import 'package:dartcloudfunctions_api/modules/deploy/deploy_api.dart';
import 'package:dartcloudfunctions_api/modules/deploy/pubspec_validation.dart';
import 'package:test/test.dart';

void main() {
  group('validateDeploymentDartEntrypointSource', () {
    test('accepts Dart entrypoints that declare main', () {
      expect(
        validateDeploymentDartEntrypointSource('''
import 'dart:io';

Future<void> main(List<String> args) async {
  stdout.writeln('ok');
}
'''),
        isNull,
      );
    });

    test('rejects entrypoints without a Dart main function', () {
      expect(
        validateDeploymentDartEntrypointSource('''
function hello() {
  console.log("Hello World!");
}
''', entryFileName: 'main.dart'),
        contains('main() function'),
      );
    });
  });

  group('inferDeploymentCodeEntryFileName', () {
    test('keeps uploaded dart file names and strips generated prefixes', () {
      expect(
        inferDeploymentCodeEntryFileName(
          'gs://bucket/projects/proj/users/user/files/1762322053484-main.dart',
        ),
        'main.dart',
      );
      expect(
        inferDeploymentCodeEntryFileName(
          'https://dcfstorage.blob.core.windows.net/functions/projects/proj/files/1762322053484-handler.dart?sv=test',
        ),
        'handler.dart',
      );
    });

    test('falls back to main.dart for inline content', () {
      expect(
        inferDeploymentCodeEntryFileName(
          'import "dart:io";\nvoid main() => stdout.writeln("ok");',
        ),
        'main.dart',
      );
    });
  });

  group('parseAzureBlobArtifactSource', () {
    test('extracts storage account, container, and object path', () {
      final source = parseAzureBlobArtifactSource(
        'https://dcfstorage12345.blob.core.windows.net/'
        'dcf-container/projects/proj/users/user/files/1776595097399-pubspec.yaml',
      );

      expect(source, isNotNull);
      expect(source!.storageAccountName, 'dcfstorage12345');
      expect(source.containerName, 'dcf-container');
      expect(
        source.objectPath,
        'projects/proj/users/user/files/1776595097399-pubspec.yaml',
      );
    });

    test('returns null for non-Azure URLs', () {
      expect(
        parseAzureBlobArtifactSource(
          'https://storage.googleapis.com/bucket/path/main.dart',
        ),
        isNull,
      );
    });
  });

  group('pubspecHasSdkConstraint', () {
    test('accepts pubspecs with environment sdk', () {
      expect(
        pubspecHasSdkConstraint('''
name: sample_function
environment:
  sdk: ^3.0.0
dependencies:
  shelf: ^1.4.2
'''),
        isTrue,
      );
    });

    test('accepts inline environment sdk maps', () {
      final validation = validatePubspecForDeployment('''
name: sample_function
environment: { sdk: ">=3.10.0 <3.12.0" }
dependencies:
  shelf: ^1.4.2
''');

      expect(validation.isValid, isTrue);
      expect(validation.sdkConstraint, '>=3.10.0 <3.12.0');
    });

    test('rejects pubspecs without environment sdk', () {
      expect(
        pubspecHasSdkConstraint('''
name: sample_function
dependencies:
  shelf: ^1.4.2
'''),
        isFalse,
      );
    });

    test('reports YAML parse failures clearly', () {
      final validation = validatePubspecForDeployment('''
name: sample_function
environment:
  sdk: ">=3.10.0 <3.12.0"
dependencies:
  shelf: [1, 2
''');

      expect(validation.isValid, isFalse);
      expect(validation.error, contains('not valid YAML'));
    });

    test('rejects sdk constraints outside the allowed runtime windows', () {
      final validation = validatePubspecForDeployment(
        '''
name: sample_function
environment:
  sdk: ">=3.0.0 <4.0.0"
dependencies:
  shelf: ^1.4.2
''',
        runtimeVersion: '3.11.0',
        allowedRuntimeVersions: const ['3.11.0', '3.10.0'],
      );

      expect(validation.isValid, isFalse);
      expect(validation.error, contains('supported Dart runtime windows'));
    });

    test('rejects sdk constraints that do not allow the selected runtime', () {
      final validation = validatePubspecForDeployment(
        '''
name: sample_function
environment:
  sdk: ">=3.10.0 <3.11.0"
dependencies:
  shelf: ^1.4.2
''',
        runtimeVersion: '3.11.0',
        allowedRuntimeVersions: const ['3.11.0', '3.10.0'],
      );

      expect(validation.isValid, isFalse);
      expect(
        validation.error,
        contains('does not allow the selected Dart runtime'),
      );
    });

    test(
      'normalizes missing sdk constraint using the runtime minor window',
      () {
        final normalized = normalizePubspecForDeployment('''
name: sample_function
dependencies:
  shelf: ^1.4.2
''', runtimeVersion: '3.11.0');

        final validation = validatePubspecForDeployment(
          normalized,
          runtimeVersion: '3.11.0',
          allowedRuntimeVersions: const ['3.11.0', '3.10.0'],
        );
        expect(validation.isValid, isTrue);
        expect(validation.sdkConstraint, '>=3.11.0 <3.12.0');
        expect(normalized, contains('environment:'));
      },
    );

    test('fills missing sdk inside an existing environment block', () {
      final normalized = normalizePubspecForDeployment('''
name: sample_function
environment:
  flutter: ">=3.22.0"
dependencies:
  shelf: ^1.4.2
''', runtimeVersion: '3.10.0');

      final validation = validatePubspecForDeployment(
        normalized,
        runtimeVersion: '3.10.0',
        allowedRuntimeVersions: const ['3.11.0', '3.10.0'],
      );
      expect(validation.isValid, isTrue);
      expect(validation.sdkConstraint, '>=3.10.0 <3.11.0');
    });

    test('uses a safe fallback when runtime is unavailable', () {
      final normalized = normalizePubspecForDeployment('''
name: sample_function
dependencies:
  shelf: ^1.4.2
''');

      final validation = validatePubspecForDeployment(normalized);
      expect(validation.isValid, isTrue);
      expect(validation.sdkConstraint, '>=3.0.0 <4.0.0');
    });

    test('normalizes stable Dart Docker base image to selected runtime', () {
      final normalized = normalizeDockerfileForRuntime('''
FROM dart:stable AS build

WORKDIR /app
''', runtimeVersion: '3.12.2');

      expect(normalized, contains('FROM dart:3.12 AS build'));
      expect(normalized, isNot(contains('dart:stable')));
    });

    test('leaves Dockerfile unchanged when runtime is unavailable', () {
      const dockerfile = '''
FROM dart:stable

WORKDIR /app
''';

      expect(normalizeDockerfileForRuntime(dockerfile), dockerfile);
    });
  });

  group('validateDeploymentArchiveEntries', () {
    test('accepts nested archives with required deployment files', () {
      final validation = validateDeploymentArchiveEntries([
        'build/Dockerfile',
        'build/pubspec.yaml',
        'build/main.dart',
      ]);

      expect(validation.isValid, isTrue);
      expect(validation.missing, isEmpty);
      expect(validation.dartEntries, contains('build/main.dart'));
    });

    test('reports missing required entries', () {
      final validation = validateDeploymentArchiveEntries(['build/Dockerfile']);

      expect(validation.isValid, isFalse);
      expect(validation.missing, containsAll(['pubspec.yaml', '*.dart']));
    });
  });

  group('selectRecentArtifactSourceOverrides', () {
    test('chooses the latest recent upload for each artifact type', () {
      final overrides = selectRecentArtifactSourceOverrides(
        [
          'https://storage.blob.core.windows.net/container/projects/proj/users/user/files/1710000000000-main.dart',
          'https://storage.blob.core.windows.net/container/projects/proj/users/user/files/1710000001000-Dockerfile',
          'https://storage.blob.core.windows.net/container/projects/proj/users/user/files/1710000002000-pubspec.yaml',
          'https://storage.blob.core.windows.net/container/projects/proj/users/user/files/1710000003000-handler.dart',
        ],
        updatedAfter: DateTime.utc(2024, 3, 1),
        now: DateTime.utc(2024, 3, 9),
      );

      expect(overrides['code_file'], contains('1710000003000-handler.dart'));
      expect(overrides['docker_file'], contains('1710000001000-Dockerfile'));
      expect(overrides['pubspec_yaml'], contains('1710000002000-pubspec.yaml'));
    });

    test('ignores uploads older than the effective threshold', () {
      final overrides = selectRecentArtifactSourceOverrides(
        [
          'https://storage.blob.core.windows.net/container/projects/proj/users/user/files/1700000000000-main.dart',
          'https://storage.blob.core.windows.net/container/projects/proj/users/user/files/1700000001000-pubspec.yaml',
        ],
        updatedAfter: DateTime.utc(2024, 3, 5),
        now: DateTime.utc(2024, 3, 9),
      );

      expect(overrides, isEmpty);
    });
  });

  group('strict artifact rollout helpers', () {
    test('requires explicit artifacts only when strict mode is enabled', () {
      expect(
        requiresExplicitDeploymentArtifacts(
          strictArtifactValidationEnabled: true,
          hasExplicitArtifactSource: false,
        ),
        isTrue,
      );
      expect(
        requiresExplicitDeploymentArtifacts(
          strictArtifactValidationEnabled: true,
          hasExplicitArtifactSource: true,
        ),
        isFalse,
      );
      expect(
        requiresExplicitDeploymentArtifacts(
          strictArtifactValidationEnabled: false,
          hasExplicitArtifactSource: false,
        ),
        isFalse,
      );
      expect(
        allowsFunctionRecordArtifactFallback(
          strictArtifactValidationEnabled: false,
          hasExplicitArtifactSource: false,
        ),
        isTrue,
      );
      expect(
        allowsFunctionRecordArtifactFallback(
          strictArtifactValidationEnabled: false,
          hasExplicitArtifactSource: true,
        ),
        isFalse,
      );
      expect(
        allowsFunctionRecordArtifactFallback(
          strictArtifactValidationEnabled: true,
          hasExplicitArtifactSource: false,
        ),
        isFalse,
      );
    });

    test('builds compatibility warnings with upload override detail', () {
      final warnings = buildCompatibilityArtifactWarnings(
        usedUploadOverrides: true,
      );

      expect(warnings, hasLength(3));
      expect(warnings.first, contains('Compatibility fallback'));
      expect(warnings.last, contains('override'));
      expect(strictDeploymentArtifactValidationMessage(), contains('Strict'));
    });
  });
}
