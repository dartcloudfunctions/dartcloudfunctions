import 'package:dartcloudfunctions_core/entities/function.dart';

/// Retained only to keep old imports compiling while AWS deployment runs through
/// the async provider deployment flow and `deploy.sh` with AWS OIDC.
class AWSDeployer {
  final String webhookBaseUrl;
  final Map<String, dynamic> credentials;

  AWSDeployer({required this.webhookBaseUrl, required this.credentials});

  String get providerName => 'aws';

  bool canHandle(String provider) => provider.toLowerCase() == 'aws';

  Future<void> deploy(FunctionModel function) async {
    throw UnsupportedError(
      'Legacy AWSDeployer is retired. Use the async AWS provider deployment '
      'flow with OIDC role_arn, AWS_WEB_IDENTITY_TOKEN_FILE, S3 bucket, and '
      'CodeBuild project configuration.',
    );
  }
}
