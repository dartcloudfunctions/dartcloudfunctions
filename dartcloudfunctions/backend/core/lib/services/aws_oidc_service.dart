import 'dart:convert';
import 'dart:io';

import 'package:dartcloudfunctions_core/entities/integration.dart';
import 'package:dartcloudfunctions_infra/persistence/integration_repository.dart';
import 'package:ds_standard_features/ds_standard_features.dart' as http;

/// Generates the exact AWS CLI commands the customer must run to set up
/// OIDC federation between DCF's GKE cluster and their AWS account.
///
/// Architecture:
///   DCF GKE pod (KSA subject resolved from runtime token or env)
///     → presents GKE OIDC token to AWS STS
///       → AssumeRoleWithWebIdentity (no long-lived keys)
///         → short-lived session token for AWS API calls
///
/// The customer runs these commands ONCE from their AWS CLI terminal.
/// DCF then uses sts:AssumeRoleWithWebIdentity for all subsequent calls.
class AwsOidcService {
  final IntegrationRepository repository;
  final http.Client httpClient;

  // Your GKE cluster details — set these in env for your infra.
  static final String _gkeIssuer =
      Platform.environment['GKE_OIDC_ISSUER'] ??
      'https://container.googleapis.com/v1/projects/aortem-prod'
          '/locations/us-central1/clusters/aortem-infrastructure-core-new';

  static String get _ksa {
    final explicit = (Platform.environment['GKE_KSA'] ?? '').trim();
    if (explicit.isNotEmpty) {
      return explicit;
    }

    final namespace =
        (Platform.environment['POD_NAMESPACE'] ??
                Platform.environment['K8S_NAMESPACE'] ??
                Platform.environment['NAMESPACE'] ??
                'default')
            .trim();
    final serviceAccountName =
        (Platform.environment['K8S_SERVICE_ACCOUNT_NAME'] ??
                Platform.environment['SERVICE_ACCOUNT_NAME'] ??
                'default')
            .trim();
    return 'system:serviceaccount:$namespace:$serviceAccountName';
  }

  static const String _thumbprint = '9e99a48a9960b14926bb7f3b02e22da0afd10df6';

  static const String _defaultWebIdentityTokenPath =
      '/var/run/secrets/kubernetes.io/serviceaccount/token';

  // Issuer host without protocol — used as the OIDC provider ID in IAM
  static String _issuerHostFor(String issuer) =>
      issuer.replaceFirst(RegExp(r'^https://'), '');

  static String get _webIdentityTokenPath {
    final fromAws = (Platform.environment['AWS_WEB_IDENTITY_TOKEN_FILE'] ?? '')
        .trim();
    if (fromAws.isNotEmpty) return fromAws;

    final fromCustom = (Platform.environment['AWS_OIDC_TOKEN_FILE'] ?? '')
        .trim();
    if (fromCustom.isNotEmpty) return fromCustom;

    return _defaultWebIdentityTokenPath;
  }

  AwsOidcService({required this.repository, http.Client? httpClient})
    : httpClient = httpClient ?? http.Client();

  // ═══════════════════════════════════════════════════════════════════════════
  // Generate setup commands — returned to the frontend for display
  // ═══════════════════════════════════════════════════════════════════════════

  /// Generates the 5-step AWS CLI setup script for the customer to run.
  /// [roleName] defaults to 'dcf-gke-role' — customer can customise.
  Future<Map<String, dynamic>> generateSetupCommands({
    String roleName = 'dcf-gke-role',
    String? policyArn,
  }) async {
    final tokenContext = await _tryLoadWebIdentityToken();
    final issuer = (tokenContext?.issuer ?? '').trim().isNotEmpty
        ? tokenContext!.issuer!
        : _gkeIssuer;
    final subject = (tokenContext?.subject ?? '').trim().isNotEmpty
        ? tokenContext!.subject!
        : _ksa;
    final issuerHost = _issuerHostFor(issuer);

    final warnings = <String>[];
    if (tokenContext == null) {
      warnings.add(
        'Could not read runtime web identity token at "$_webIdentityTokenPath". '
        'Using configured issuer/KSA defaults.',
      );
    } else if (!tokenContext.audiences.contains('sts.amazonaws.com')) {
      warnings.add(
        'Runtime token audience does not include "sts.amazonaws.com". '
        'Mount a projected service account token with audience sts.amazonaws.com '
        'or set AWS_WEB_IDENTITY_TOKEN_FILE to that token path.',
      );
    }

    // Build the trust policy as a plain Map — no toEncodable needed
    final trustPolicyMap = {
      'Version': '2012-10-17',
      'Statement': [
        {
          'Effect': 'Allow',
          'Principal': {
            'Federated': 'arn:aws:iam::<ACCOUNT_ID>:oidc-provider/$issuerHost',
          },
          'Action': 'sts:AssumeRoleWithWebIdentity',
          'Condition': {
            'StringEquals': {
              '$issuerHost:sub': subject,
              '$issuerHost:aud': 'sts.amazonaws.com',
            },
          },
        },
      ],
    };

    // Pretty-print with 2-space indenting
    final prettyPolicy = const JsonEncoder.withIndent(
      '  ',
    ).convert(trustPolicyMap);
    final permissionsPolicyMap = {
      'Version': '2012-10-17',
      'Statement': [
        {
          'Sid': 'DcfS3Artifacts',
          'Effect': 'Allow',
          'Action': ['s3:GetBucketLocation', 's3:ListBucket'],
          'Resource': 'arn:aws:s3:::<DCF_ARTIFACT_BUCKET>',
        },
        {
          'Sid': 'DcfS3Objects',
          'Effect': 'Allow',
          'Action': ['s3:GetObject', 's3:PutObject', 's3:DeleteObject'],
          'Resource': 'arn:aws:s3:::<DCF_ARTIFACT_BUCKET>/*',
        },
        {
          'Sid': 'DcfCodeBuild',
          'Effect': 'Allow',
          'Action': ['codebuild:StartBuild', 'codebuild:BatchGetBuilds'],
          'Resource':
              'arn:aws:codebuild:<AWS_REGION>:<ACCOUNT_ID>:project/<CODEBUILD_PROJECT_NAME>',
        },
        {
          'Sid': 'DcfLambdaDeploymentMetadata',
          'Effect': 'Allow',
          'Action': [
            'lambda:GetFunction',
            'lambda:GetFunctionUrlConfig',
            'lambda:DeleteFunctionUrlConfig',
            'lambda:RemovePermission',
            'lambda:DeleteFunction',
          ],
          'Resource': 'arn:aws:lambda:<AWS_REGION>:<ACCOUNT_ID>:function:*',
        },
      ],
    };
    final prettyPermissionsPolicy = const JsonEncoder.withIndent(
      '  ',
    ).convert(permissionsPolicyMap);
    final cloudFormation = _buildCloudFormationArtifact(
      issuer: issuer,
      issuerHost: issuerHost,
      subject: subject,
      roleName: roleName,
    );

    return {
      'issuer': issuer,
      'ksa': subject,
      'roleName': roleName,
      'expectedAudience': 'sts.amazonaws.com',
      'recommendedSetup': 'cloudformation',
      'cloudFormation': cloudFormation,
      if (tokenContext != null)
        'runtimeToken': {
          'path': tokenContext.path,
          if (tokenContext.issuer != null) 'iss': tokenContext.issuer,
          if (tokenContext.subject != null) 'sub': tokenContext.subject,
          'aud': tokenContext.audiences,
        },
      if (warnings.isNotEmpty) 'warnings': warnings,
      'steps': [
        {
          'step': 1,
          'title': 'Confirm your AWS identity',
          'description': 'Verify you are logged in as an IAM admin.',
          'commands': ['aws sts get-caller-identity'],
          'saveOutput': 'Copy your Account ID — you need it in the next steps.',
        },
        {
          'step': 2,
          'title': 'Create OIDC Identity Provider',
          'description':
              'Registers DCF\'s GKE cluster as a trusted identity provider in your AWS account.',
          'commands': [
            'aws iam create-open-id-connect-provider \\\n'
                '  --url $issuer \\\n'
                '  --client-id-list sts.amazonaws.com \\\n'
                '  --thumbprint-list $_thumbprint',
          ],
          'verify': 'aws iam list-open-id-connect-providers',
          'verifyExpect':
              'You should see: arn:aws:iam::<ACCOUNT_ID>:oidc-provider/$issuerHost',
        },
        {
          'step': 3,
          'title': 'Create the trust policy file',
          'description':
              'Save this JSON as trust-policy.json on your machine. '
              'Replace <ACCOUNT_ID> with your account ID from Step 1.',
          'filename': 'trust-policy.json',
          'content': prettyPolicy,
        },
        {
          'step': 4,
          'title': 'Create the IAM Role',
          'description': 'Creates the IAM role DCF will assume using OIDC.',
          'commands': [
            'aws iam create-role \\\n'
                '  --role-name $roleName \\\n'
                '  --assume-role-policy-document file://trust-policy.json',
          ],
          'saveOutput':
              'Copy the role ARN from the output — you need it for Step 5 and the DCF form.',
        },
        {
          'step': 5,
          if (policyArn != null && policyArn.trim().isNotEmpty) ...{
            'title': 'Attach permissions to the role',
            'description':
                'Attach the managed policy selected for this AWS test role.',
            'commands': [
              'aws iam attach-role-policy \\\n'
                  '  --role-name $roleName \\\n'
                  '  --policy-arn ${policyArn.trim()}',
            ],
            'note':
                'The policy must allow S3 artifact access and CodeBuild start/read actions for the resources DCF will use.',
          } else ...{
            'title': 'Create and attach the runtime permissions policy',
            'description':
                'Save this JSON as dcf-runtime-policy.json. Replace the bucket, region, account, and CodeBuild project placeholders before running the command.',
            'filename': 'dcf-runtime-policy.json',
            'content': prettyPermissionsPolicy,
            'commands': [
              'aws iam put-role-policy \\\n'
                  '  --role-name $roleName \\\n'
                  '  --policy-name DcfRuntimeAccess \\\n'
                  '  --policy-document file://dcf-runtime-policy.json',
            ],
            'note':
                'DCF supplies the standard buildspec when starting CodeBuild. The CodeBuild project service role still needs permissions to read the artifact, push to ECR, and create or update the Lambda resources.',
          },
        },
      ],
      'finalStep': {
        'title': 'Prepare your Role ARN for verification',
        'description': 'Continue to verification to paste your IAM Role ARN.',
        'roleArnFormat': 'arn:aws:iam::<ACCOUNT_ID>:role/$roleName',
      },
    };
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Verify — assume role and call STS to confirm setup worked
  // ═══════════════════════════════════════════════════════════════════════════

  Map<String, dynamic> _buildCloudFormationArtifact({
    required String issuer,
    required String issuerHost,
    required String subject,
    required String roleName,
  }) {
    const filename = 'dartcloudfunctions-aws-onboarding.yaml';
    const stackName = 'dartcloudfunctions-aws-integration';
    final template = _buildCloudFormationTemplate(
      issuer: issuer,
      issuerHost: issuerHost,
      subject: subject,
      roleName: roleName,
    );
    final deployCommand = [
      'aws cloudformation deploy \\',
      '  --stack-name $stackName \\',
      '  --template-file $filename \\',
      '  --capabilities CAPABILITY_NAMED_IAM \\',
      '  --parameter-overrides DcfRoleName=$roleName',
    ].join('\n');

    return {
      'type': 'cloudformation',
      'scope': 'poc-minimal-oidc-s3',
      'filename': filename,
      'stackName': stackName,
      'content': template,
      'deployCommand': deployCommand,
      'outputsRequiredByDcf': [
        'DcfRoleArn',
        'ArtifactBucketName',
        'OidcProviderArn',
        'Region',
      ],
      'notes': [
        'This POC creates the DCF AWS OIDC provider, assumable role, and a private S3 artifact bucket.',
        'CodeBuild, ECR, and Lambda resource creation remain deferred until the CloudFormation path is validated.',
        'Deploy with CAPABILITY_NAMED_IAM because the stack creates a named IAM role.',
      ],
    };
  }

  String _buildCloudFormationTemplate({
    required String issuer,
    required String issuerHost,
    required String subject,
    required String roleName,
  }) {
    final escapedIssuer = _yamlSingleQuote(issuer);
    final escapedSubject = _yamlSingleQuote(subject);
    final escapedRoleName = _yamlSingleQuote(roleName);
    final escapedThumbprint = _yamlSingleQuote(_thumbprint);

    return '''
AWSTemplateFormatVersion: '2010-09-09'
Description: DartCloudFunctions AWS OIDC onboarding POC. Creates the OIDC provider, DCF assumable role, and a private artifact bucket.

Parameters:
  DcfRoleName:
    Type: String
    Default: $escapedRoleName
    Description: IAM role name DCF will assume through OIDC.
    MinLength: 1
    MaxLength: 64
    AllowedPattern: '^[A-Za-z0-9+=,.@_-]+\$'
  DcfArtifactBucketName:
    Type: String
    Default: ''
    Description: Optional globally unique artifact bucket name. Leave blank for CloudFormation to generate one.

Conditions:
  HasArtifactBucketName: !Not [!Equals [!Ref DcfArtifactBucketName, '']]

Resources:
  DcfOidcProvider:
    Type: AWS::IAM::OIDCProvider
    Properties:
      Url: $escapedIssuer
      ClientIdList:
        - sts.amazonaws.com
      ThumbprintList:
        - $escapedThumbprint

  DcfArtifactBucket:
    Type: AWS::S3::Bucket
    Properties:
      BucketName: !If [HasArtifactBucketName, !Ref DcfArtifactBucketName, !Ref AWS::NoValue]
      PublicAccessBlockConfiguration:
        BlockPublicAcls: true
        BlockPublicPolicy: true
        IgnorePublicAcls: true
        RestrictPublicBuckets: true
      BucketEncryption:
        ServerSideEncryptionConfiguration:
          - ServerSideEncryptionByDefault:
              SSEAlgorithm: AES256
      VersioningConfiguration:
        Status: Enabled

  DcfAssumableRole:
    Type: AWS::IAM::Role
    Properties:
      RoleName: !Ref DcfRoleName
      Description: Role assumed by DartCloudFunctions through GKE OIDC.
      AssumeRolePolicyDocument:
        Version: '2012-10-17'
        Statement:
          - Effect: Allow
            Principal:
              Federated: !Ref DcfOidcProvider
            Action: sts:AssumeRoleWithWebIdentity
            Condition:
              StringEquals:
                "$issuerHost:sub": $escapedSubject
                "$issuerHost:aud": sts.amazonaws.com
      Policies:
        - PolicyName: DcfRuntimeS3Access
          PolicyDocument:
            Version: '2012-10-17'
            Statement:
              - Sid: DcfArtifactBucketList
                Effect: Allow
                Action:
                  - s3:GetBucketLocation
                  - s3:ListBucket
                Resource: !Sub 'arn:\${AWS::Partition}:s3:::\${DcfArtifactBucket}'
              - Sid: DcfArtifactObjects
                Effect: Allow
                Action:
                  - s3:GetObject
                  - s3:PutObject
                  - s3:DeleteObject
                Resource: !Sub 'arn:\${AWS::Partition}:s3:::\${DcfArtifactBucket}/*'

Outputs:
  DcfRoleArn:
    Description: IAM role ARN to paste into DCF verification.
    Value: !GetAtt DcfAssumableRole.Arn
  ArtifactBucketName:
    Description: Private S3 artifact bucket created for DCF POC validation.
    Value: !Ref DcfArtifactBucket
  OidcProviderArn:
    Description: IAM OIDC provider trusted by the DCF role.
    Value: !Ref DcfOidcProvider
  Region:
    Description: AWS region where the stack was deployed.
    Value: !Ref AWS::Region
  DcfOidcIssuer:
    Description: DCF OIDC issuer used by this stack.
    Value: $escapedIssuer
  DcfOidcSubject:
    Description: DCF Kubernetes service account subject trusted by this stack.
    Value: $escapedSubject
''';
  }

  String _yamlSingleQuote(String value) {
    return "'${value.replaceAll("'", "''")}'";
  }

  /// Verifies the OIDC trust is working by reading the GKE SA token and
  /// calling AWS STS AssumeRoleWithWebIdentity.
  /// Stores the role ARN and verification timestamp in the integration config.
  Future<Map<String, dynamic>> verifyOidcSetup({
    required String projectId,
    required String roleArn,
    required String region,
  }) async {
    try {
      // Read the GKE projected SA token
      final tokenContext = await _loadWebIdentityToken();
      final webIdentityToken = tokenContext.token;

      // Call STS AssumeRoleWithWebIdentity
      final result = await _assumeRoleWithWebIdentity(
        roleArn: roleArn,
        region: region,
        webIdentityToken: webIdentityToken,
        roleSessionName: 'dcf-verify',
        tokenContext: tokenContext,
      );

      final now = DateTime.now().toUtc();
      final existing = await _findAwsIntegration(projectId);
      final nextConfig = {
        ...?existing?.config,
        'role_arn': roleArn,
        'region': region,
        'auth_type': 'oidc_web_identity',
        'oidc_issuer': tokenContext.issuer ?? _gkeIssuer,
        if (tokenContext.subject != null) 'oidc_subject': tokenContext.subject,
        'oidc_token_path': tokenContext.path,
        if (tokenContext.audiences.isNotEmpty)
          'oidc_token_audiences': tokenContext.audiences,
        'verified_at': now.toIso8601String(),
        'aws_account_id': result['accountId'],
      };

      if (existing != null) {
        await repository.updateIntegration(
          existing.copyWith(
            config: nextConfig,
            status: 'connected',
            updatedAt: now,
          ),
        );
      } else {
        await repository.createIntegration(
          Integration(
            projectId: projectId,
            provider: 'aws',
            accountIdentifier: result['accountId'],
            config: nextConfig,
            status: 'connected',
            createdAt: now,
            updatedAt: now,
          ),
        );
      }

      return {
        'success': true,
        'message': 'AWS OIDC trust verified successfully',
        'accountId': result['accountId'],
        'roleArn': roleArn,
        'verifiedAt': now.toIso8601String(),
      };
    } on Exception catch (e) {
      return {
        'success': false,
        'message': e.toString().replaceFirst('Exception: ', ''),
      };
    }
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // PRIVATE — STS AssumeRoleWithWebIdentity
  // ═══════════════════════════════════════════════════════════════════════════

  Future<Map<String, dynamic>> _assumeRoleWithWebIdentity({
    required String roleArn,
    required String region,
    required String webIdentityToken,
    required String roleSessionName,
    required _WebIdentityTokenContext tokenContext,
  }) async {
    final endpoint = 'sts.$region.amazonaws.com';
    final date = DateTime.now().toUtc();
    final az = _amzDate(date);

    // Build query string — STS uses body params for AssumeRoleWithWebIdentity
    final params = {
      'Action': 'AssumeRoleWithWebIdentity',
      'Version': '2011-06-15',
      'RoleArn': roleArn,
      'RoleSessionName': roleSessionName,
      'WebIdentityToken': webIdentityToken,
      'DurationSeconds': '3600',
    };
    final encodedParams = params.entries
        .map(
          (e) =>
              '${Uri.encodeComponent(e.key)}=${Uri.encodeComponent(e.value)}',
        )
        .join('&');

    try {
      final res = await httpClient
          .post(
            Uri.parse('https://$endpoint/'),
            headers: {
              'Content-Type':
                  'application/x-www-form-urlencoded; charset=utf-8',
              'Host': endpoint,
              'X-Amz-Date': az,
            },
            body: encodedParams,
          )
          .timeout(const Duration(seconds: 15));

      if (res.statusCode == 200) {
        final accountMatch = RegExp(
          r'<Account>(\d{12})</Account>',
        ).firstMatch(res.body);
        final assumedRoleArnAccountMatch = RegExp(
          r'<Arn>arn:aws:sts::(\d{12}):assumed-role/',
        ).firstMatch(res.body);
        return {
          'accountId':
              accountMatch?.group(1) ??
              assumedRoleArnAccountMatch?.group(1) ??
              'unknown',
          'sessionToken': RegExp(
            r'<SessionToken>([^<]+)</SessionToken>',
          ).firstMatch(res.body)?.group(1),
        };
      }

      // Parse error response
      final errCode =
          RegExp(r'<Code>([^<]+)</Code>').firstMatch(res.body)?.group(1) ?? '';
      final errMsg =
          RegExp(
            r'<Message>([^<]+)</Message>',
          ).firstMatch(res.body)?.group(1) ??
          res.body;

      if (errCode == 'InvalidIdentityToken') {
        final issuer = tokenContext.issuer ?? 'unknown';
        final issuerHost = issuer == 'unknown'
            ? 'unknown'
            : _issuerHostFor(issuer);
        final subject = tokenContext.subject ?? 'unknown';
        final audiences = tokenContext.audiences.isEmpty
            ? 'unknown'
            : tokenContext.audiences.join(', ');
        throw Exception(
          'Invalid OIDC token. '
          'Verify that IAM trust policy exactly matches runtime token claims '
          '(case-sensitive). Runtime token: '
          'iss="$issuer", sub="$subject", aud="$audiences". '
          'Trust policy StringEquals must include '
          '"$issuerHost:sub"="$subject" and "$issuerHost:aud"="sts.amazonaws.com".',
        );
      }
      if (errCode == 'AccessDenied') {
        throw Exception(
          'Access denied assuming role "$roleArn". '
          'Check the trust policy allows the GKE OIDC issuer/subject.',
        );
      }
      throw Exception(
        'STS AssumeRoleWithWebIdentity failed ($errCode): $errMsg',
      );
    } catch (e) {
      if (e.toString().startsWith('Exception:')) rethrow;
      throw Exception('AWS STS call failed: $e');
    }
  }

  // ── Date helpers ──────────────────────────────────────────────────────────

  String _dateStamp(DateTime d) =>
      '${d.year}${d.month.toString().padLeft(2, '0')}${d.day.toString().padLeft(2, '0')}';

  String _amzDate(DateTime d) =>
      '${_dateStamp(d)}T'
      '${d.hour.toString().padLeft(2, '0')}'
      '${d.minute.toString().padLeft(2, '0')}'
      '${d.second.toString().padLeft(2, '0')}Z';

  // ── Repo helper ───────────────────────────────────────────────────────────

  Future<Integration?> _findAwsIntegration(String projectId) async {
    final list = await repository.getIntegrationsByProject(projectId);
    return list.where((x) => x.provider == 'aws').firstOrNull;
  }

  void dispose() => httpClient.close();

  Future<_WebIdentityTokenContext> _loadWebIdentityToken() async {
    final tokenPath = _webIdentityTokenPath;
    final tokenFile = File(tokenPath);
    if (!await tokenFile.exists()) {
      throw Exception(
        'Web identity token not found at "$tokenPath". '
        'Set AWS_WEB_IDENTITY_TOKEN_FILE (or AWS_OIDC_TOKEN_FILE) to a mounted '
        'token path with audience "sts.amazonaws.com".',
      );
    }

    final token = (await tokenFile.readAsString()).trim();
    if (token.isEmpty) {
      throw Exception(
        'Web identity token file "$tokenPath" is empty. '
        'Mount a projected service account token with audience '
        '"sts.amazonaws.com".',
      );
    }

    final claims = _tryDecodeJwtClaims(token);
    final issuer = claims?['iss']?.toString().trim();
    final subject = claims?['sub']?.toString().trim();
    final audiences = _normalizeAudiences(claims?['aud']);

    return _WebIdentityTokenContext(
      path: tokenPath,
      token: token,
      issuer: issuer?.isNotEmpty == true ? issuer : null,
      subject: subject?.isNotEmpty == true ? subject : null,
      audiences: audiences,
    );
  }

  Future<_WebIdentityTokenContext?> _tryLoadWebIdentityToken() async {
    try {
      return await _loadWebIdentityToken();
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic>? _tryDecodeJwtClaims(String jwt) {
    try {
      final parts = jwt.split('.');
      if (parts.length < 2) return null;
      final payload = parts[1];
      final normalized = base64Url.normalize(payload);
      final decoded = utf8.decode(base64Url.decode(normalized));
      final claims = jsonDecode(decoded);
      if (claims is Map<String, dynamic>) return claims;
      return null;
    } catch (_) {
      return null;
    }
  }

  List<String> _normalizeAudiences(dynamic audClaim) {
    if (audClaim == null) return const <String>[];
    if (audClaim is String) {
      final v = audClaim.trim();
      return v.isEmpty ? const <String>[] : <String>[v];
    }
    if (audClaim is List) {
      return audClaim
          .map((v) => v?.toString().trim() ?? '')
          .where((v) => v.isNotEmpty)
          .toList();
    }
    final v = audClaim.toString().trim();
    return v.isEmpty ? const <String>[] : <String>[v];
  }
}

class _WebIdentityTokenContext {
  final String path;
  final String token;
  final String? issuer;
  final String? subject;
  final List<String> audiences;

  const _WebIdentityTokenContext({
    required this.path,
    required this.token,
    required this.issuer,
    required this.subject,
    required this.audiences,
  });
}
