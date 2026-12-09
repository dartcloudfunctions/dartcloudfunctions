import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dartcloudfunctions_api/modules/integration/gcp_impersonation_service.dart';
import 'package:dartcloudfunctions_core/entities/function.dart';
import 'package:ds_standard_features/ds_standard_features.dart' as LOGGING;
import 'package:http/http.dart' as http;

/// Google Cloud Platform deployer.
///
/// DCF's responsibility in this package stops at:
/// 1. submitting a Docker build to Cloud Build
/// 2. pushing the built image to Artifact Registry
///
/// Runtime rollout to GKE is handled downstream by platform tooling outside this
/// package. That later rollout is expected to call the deployment webhook once a
/// workload is actually running and reachable.
class GCPDeployer {
  final String webhookBaseUrl;
  final Map<String, dynamic> credentials;
  final GcpImpersonationService _gcpImpersonationService;
  final logger = LOGGING.Logger('GCPDeployer');

  GCPDeployer({
    required this.webhookBaseUrl,
    required this.credentials,
    GcpImpersonationService? gcpImpersonationService,
  }) : _gcpImpersonationService =
           gcpImpersonationService ?? GcpImpersonationService();

  String get providerName => 'gcp';

  bool canHandle(String provider) => provider.toLowerCase() == 'gcp';

  Future<void> deploy(FunctionModel function) async {
    final projectId = _requireString(credentials, 'project_id');
    final region = _stringOrDefault(
      credentials,
      'artifact_registry_region',
      _stringOrDefault(credentials, 'region', 'us-central1'),
    );
    final artifactRepository = _stringOrDefault(
      credentials,
      'artifact_repository',
      Platform.environment['GCP_ARTIFACT_REPOSITORY'] ?? 'dartcloudfunctions',
    );
    final bucketName = _stringOrDefault(
      credentials,
      'bucket_name',
      'dcf-test-bucket',
    );

    try {
      logger.info('Starting GCP image build for ${function.name}');
      logger.info('   Function ID: ${function.id}');
      logger.info('   Project ID: $projectId');
      logger.info('   Artifact Registry Repo: $artifactRepository');

      final buildConfig = _createCloudBuildConfig(
        function: function,
        projectId: projectId,
        artifactRegistryRegion: region,
        artifactRepository: artifactRepository,
        bucketName: bucketName,
      );

      final build = await _submitCloudBuild(
        projectId: projectId,
        buildConfig: buildConfig,
      );

      final buildId = build['id']?.toString();
      if (buildId == null || buildId.isEmpty) {
        throw StateError('Cloud Build response did not include a build ID.');
      }

      final imageRef = _imageRef(
        function: function,
        projectId: projectId,
        artifactRegistryRegion: region,
        artifactRepository: artifactRepository,
      );

      logger.info('Cloud Build submitted successfully');
      logger.info('   Build ID: $buildId');
      logger.info('   Image: $imageRef');

      final terminalStatus = await _waitForBuildCompletion(
        projectId: projectId,
        buildId: buildId,
      );

      if (terminalStatus == 'SUCCESS') {
        await _sendBuildWebhook(
          functionId: function.id,
          status: 'success',
          logFile:
              'Docker image built and pushed to Artifact Registry: $imageRef',
        );

        logger.info('Artifact Registry image published for ${function.name}');
        logger.info(
          '   Downstream GKE rollout is handled outside this package',
        );
        return;
      }

      await _sendBuildWebhook(
        functionId: function.id,
        status: 'failed',
        logFile: 'Cloud Build finished with status: $terminalStatus',
      );

      throw Exception('Cloud Build finished with status: $terminalStatus');
    } catch (e, stackTrace) {
      logger.severe('GCP Artifact Registry build failed', e, stackTrace);
      rethrow;
    }
  }

  Map<String, dynamic> _createCloudBuildConfig({
    required FunctionModel function,
    required String projectId,
    required String artifactRegistryRegion,
    required String artifactRepository,
    required String bucketName,
  }) {
    final imageRef = _imageRef(
      function: function,
      projectId: projectId,
      artifactRegistryRegion: artifactRegistryRegion,
      artifactRepository: artifactRepository,
    );

    return {
      'steps': [
        {
          'name': 'gcr.io/cloud-builders/docker',
          'args': ['build', '-t', imageRef, '-f', 'Dockerfile', '.'],
        },
        {
          'name': 'gcr.io/cloud-builders/docker',
          'args': ['push', imageRef],
        },
      ],
      'images': [imageRef],
      'timeout': '1200s',
      'options': {
        'logging': 'CLOUD_LOGGING_ONLY',
        'machineType': 'E2_HIGHCPU_8',
      },
      'source': {
        'storageSource': {
          'bucket': bucketName,
          'object':
              'projects/${function.projectId}/functions/${function.id}.tar.gz',
        },
      },
      'substitutions': {
        '_FUNCTION_ID': function.id,
        '_FUNCTION_NAME': function.name,
      },
    };
  }

  Future<Map<String, dynamic>> _submitCloudBuild({
    required String projectId,
    required Map<String, dynamic> buildConfig,
  }) async {
    final accessToken = await _getAccessToken();

    final response = await http.post(
      Uri.parse(
        'https://cloudbuild.googleapis.com/v1/projects/$projectId/builds',
      ),
      headers: {
        'Authorization': 'Bearer $accessToken',
        'Content-Type': 'application/json',
      },
      body: jsonEncode(buildConfig),
    );

    if (response.statusCode != 200 && response.statusCode != 201) {
      throw Exception('Cloud Build submit failed: ${response.body}');
    }

    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<String> _waitForBuildCompletion({
    required String projectId,
    required String buildId,
  }) async {
    final accessToken = await _getAccessToken();

    const terminalStates = {
      'SUCCESS',
      'FAILURE',
      'INTERNAL_ERROR',
      'TIMEOUT',
      'CANCELLED',
      'EXPIRED',
    };

    for (var attempt = 0; attempt < 120; attempt++) {
      final response = await http.get(
        Uri.parse(
          'https://cloudbuild.googleapis.com/v1/projects/$projectId/builds/$buildId',
        ),
        headers: {'Authorization': 'Bearer $accessToken'},
      );

      if (response.statusCode != 200) {
        throw Exception(
          'Cloud Build status lookup failed (${response.statusCode}): ${response.body}',
        );
      }

      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final status = (body['status'] ?? 'UNKNOWN').toString();

      logger.info('Cloud Build $buildId status: $status');

      if (terminalStates.contains(status)) {
        return status;
      }

      await Future<void>.delayed(const Duration(seconds: 5));
    }

    throw TimeoutException(
      'Timed out waiting for Cloud Build $buildId to reach a terminal state.',
    );
  }

  Future<void> _sendBuildWebhook({
    required String functionId,
    required String status,
    required String logFile,
  }) async {
    try {
      await http.post(
        Uri.parse('$webhookBaseUrl/webhooks/create-docker'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'functionId': functionId,
          'status': status,
          'logFile': logFile,
        }),
      );
    } catch (e) {
      logger.warning('Failed to send build webhook: $e');
    }
  }

  Future<String> _getAccessToken() async {
    final serviceAccountEmail = _stringOrDefault(
      credentials,
      'service_account_email',
      '',
    );
    if (serviceAccountEmail.isEmpty) {
      throw Exception(
        'Connected GCP integration must use Workload Identity Federation and include service_account_email.',
      );
    }
    final accessToken = await _gcpImpersonationService
        .exchangeProjectedKubernetesTokenForAccessToken(
          serviceAccountEmail: serviceAccountEmail,
          workloadIdentitySource: credentials,
        );
    return accessToken.accessToken;
  }

  String _imageRef({
    required FunctionModel function,
    required String projectId,
    required String artifactRegistryRegion,
    required String artifactRepository,
  }) {
    final normalizedName = function.name
        .toLowerCase()
        .replaceAll('_', '-')
        .replaceAll(RegExp(r'[^a-z0-9-]'), '-')
        .replaceAll(RegExp(r'-+'), '-')
        .replaceAll(RegExp(r'^-|-$'), '');

    final safeImageName = normalizedName.isEmpty
        ? 'dcf-function'
        : normalizedName.substring(
            0,
            normalizedName.length > 63 ? 63 : normalizedName.length,
          );

    return '${artifactRegistryRegion}-docker.pkg.dev/'
        '$projectId/$artifactRepository/$safeImageName:${function.id}';
  }

  String _requireString(Map<String, dynamic> map, String key) {
    final value = map[key]?.toString().trim() ?? '';
    if (value.isEmpty) {
      throw ArgumentError('Missing required GCP deploy credential: $key');
    }
    return value;
  }

  String _stringOrDefault(
    Map<String, dynamic> map,
    String key,
    String defaultValue,
  ) {
    final value = map[key]?.toString().trim() ?? '';
    return value.isEmpty ? defaultValue : value;
  }
}
