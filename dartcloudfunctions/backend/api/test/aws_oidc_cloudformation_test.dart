import 'package:dartcloudfunctions_core/entities/integration.dart';
import 'package:dartcloudfunctions_core/services/aws_oidc_service.dart';
import 'package:dartcloudfunctions_infra/persistence/integration_repository.dart';
import 'package:test/test.dart';

void main() {
  group('AwsOidcService CloudFormation onboarding artifact', () {
    test('generates a CloudFormation-first POC artifact', () async {
      final service = AwsOidcService(
        repository: _UnusedIntegrationRepository(),
      );

      final result = await service.generateSetupCommands(
        roleName: 'dcf-cfn-poc-role',
      );

      expect(result['recommendedSetup'], 'cloudformation');
      final cloudFormation = Map<String, dynamic>.from(
        result['cloudFormation'] as Map,
      );

      expect(cloudFormation['type'], 'cloudformation');
      expect(cloudFormation['scope'], 'poc-minimal-oidc-s3');
      expect(
        cloudFormation['filename'],
        'dartcloudfunctions-aws-onboarding.yaml',
      );
      expect(
        cloudFormation['outputsRequiredByDcf'],
        containsAll([
          'DcfRoleArn',
          'ArtifactBucketName',
          'OidcProviderArn',
          'Region',
        ]),
      );

      final template = cloudFormation['content'] as String;
      expect(template, contains('AWS::IAM::OIDCProvider'));
      expect(template, contains('AWS::IAM::Role'));
      expect(template, contains('AWS::S3::Bucket'));
      expect(template, contains('sts:AssumeRoleWithWebIdentity'));
      expect(template, contains('system:serviceaccount:default:default'));
      expect(template, isNot(contains('<ACCOUNT_ID>')));
      expect(template, isNot(contains('<DCF_ARTIFACT_BUCKET>')));

      final deployCommand = cloudFormation['deployCommand'] as String;
      expect(deployCommand, contains('aws cloudformation deploy'));
      expect(deployCommand, contains('CAPABILITY_NAMED_IAM'));
      expect(deployCommand, contains('DcfRoleName=dcf-cfn-poc-role'));

      final finalStep = Map<String, dynamic>.from(result['finalStep'] as Map);
      expect(finalStep['title'], 'Prepare your Role ARN for verification');
      expect(
        finalStep['description'],
        'Continue to verification to paste your IAM Role ARN.',
      );
      expect(finalStep['description'], isNot(contains('form below')));
    });
  });
}

class _UnusedIntegrationRepository implements IntegrationRepository {
  @override
  Future<Integration> createIntegration(Integration integration) {
    throw UnimplementedError();
  }

  @override
  Future<List<Integration>> getIntegrationsByProject(String projectId) {
    throw UnimplementedError();
  }

  @override
  Future<Integration> updateIntegration(Integration integration) {
    throw UnimplementedError();
  }
}
