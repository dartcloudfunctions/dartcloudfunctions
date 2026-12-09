import 'dart:io';

import 'package:dartcloudfunctions_api/modules/deploy/pubspec_validation.dart';

Future<void> main(List<String> args) async {
  if (args.length != 1) {
    stderr.writeln('Usage: dart run bin/pubspec_validator.dart <pubspec-path>');
    exitCode = 64;
    return;
  }

  final file = File(args.first);
  if (!await file.exists()) {
    stderr.writeln('pubspec.yaml file not found: ${file.path}');
    exitCode = 66;
    return;
  }

  final content = await file.readAsString();
  final validation = validatePubspecForDeployment(content);
  if (!validation.isValid) {
    stderr.writeln(validation.error ?? 'pubspec.yaml is invalid.');
    exitCode = 1;
    return;
  }

  stdout.writeln(
    'Validated pubspec.yaml SDK constraint: ${validation.sdkConstraint}',
  );
}
