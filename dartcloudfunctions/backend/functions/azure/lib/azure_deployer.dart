import 'dart:convert';
import 'dart:io';
import 'package:dartcloudfunctions_core/entities/function.dart';
import 'package:ds_standard_features/ds_standard_features.dart' as http;
import 'package:ds_standard_features/ds_standard_features.dart' as LOGGING;

/// Microsoft Azure deployer
/// Uses ACR Tasks for building and App Service for hosting (simplified approach)
class AzureDeployer {
  final String webhookBaseUrl;
  final Map<String, dynamic> credentials;
  final logger = LOGGING.Logger('AzureDeployer');

  AzureDeployer({required this.webhookBaseUrl, required this.credentials});

  String get providerName => 'azure';

  bool canHandle(String provider) => provider.toLowerCase() == 'azure';

  /// Deploy a function to Azure using ACR Tasks
  Future<void> deploy(FunctionModel function) async {
    try {
      logger.info('🔷 Starting Azure deployment for: ${function.name}');
      logger.info('   Function ID: ${function.id}');
      logger.info(
        '   Trigger Type: ${function.triggerType ?? "not specified"}',
      );
      logger.info('   Runtime: ${function.runtime ?? "3.2.0"}');

      final subscriptionId = credentials['subscriptionId'];
      final resourceGroup =
          credentials['resourceGroup'] ?? 'dartcloudfunctions';
      final acrName =
          credentials['acrName'] ??
          credentials['registryName'] ??
          'dartpocacr225658709';
      final appName = credentials['appName'] ?? 'dcf-poc';
      final tenantId = credentials['tenantId'];
      final clientId = credentials['clientId'];
      final clientSecret = credentials['clientSecret'];

      // 1. Download function files from GCS to local temp directory
      logger.info('📥 Downloading function files...');
      final tempDir = await _downloadFunctionFiles(function);

      // 2. Authenticate with Azure
      logger.info('🔐 Authenticating with Azure...');
      await _azureLogin(
        tenantId: tenantId,
        clientId: clientId,
        clientSecret: clientSecret,
      );

      // 3. Set subscription
      logger.info('📌 Setting Azure subscription...');
      await _setSubscription(subscriptionId);

      // 4. Get ACR login server
      logger.info('🔍 Getting ACR details...');
      final loginServer = await _getACRLoginServer(
        acrName: acrName,
        resourceGroup: resourceGroup,
      );

      // 5. Build image on ACR
      logger.info('🏗️  Building Docker image on ACR...');
      final imageTag = await _buildOnACR(
        tempDir: tempDir,
        acrName: acrName,
        function: function,
      );

      // 6. Update App Service
      logger.info('🚀 Updating App Service...');
      final endpoint = await _updateAppService(
        appName: appName,
        resourceGroup: resourceGroup,
        loginServer: loginServer,
        imageTag: imageTag,
        function: function,
      );

      // 7. Send deployment webhook
      await _sendDeploymentWebhook(
        functionId: function.id,
        status: 'success',
        endpoint: endpoint,
      );

      // 8. Clean up temp directory
      await tempDir.delete(recursive: true);

      logger.info('✅ Azure deployment completed for ${function.name}');
      logger.info('   Endpoint: $endpoint');
    } catch (e, stackTrace) {
      logger.severe('❌ Azure deployment failed', e, stackTrace);

      // Send failure webhook
      await _sendDeploymentWebhook(
        functionId: function.id,
        status: 'failed',
        endpoint: null,
      );

      rethrow;
    }
  }

  /// Download function files from GCS using gcloud CLI
  Future<Directory> _downloadFunctionFiles(FunctionModel function) async {
    final tempDir = await Directory.systemTemp.createTemp('azure-deploy-');

    try {
      // Download code file
      if (function.codeFile.isNotEmpty) {
        logger.info('   Downloading code file...');
        await _downloadFromGCS(
          function.codeFile,
          '${tempDir.path}/function.dart',
        );
      }

      // Download Dockerfile
      if (function.dockerFile.isNotEmpty) {
        logger.info('   Downloading Dockerfile...');
        await _downloadFromGCS(
          function.dockerFile,
          '${tempDir.path}/Dockerfile',
        );
      }

      // Download pubspec.yaml
      if (function.pubspecYamlFile.isNotEmpty) {
        logger.info('   Downloading pubspec.yaml...');
        await _downloadFromGCS(
          function.pubspecYamlFile,
          '${tempDir.path}/pubspec.yaml',
        );
      }

      logger.info('✅ Files downloaded to: ${tempDir.path}');
      return tempDir;
    } catch (e) {
      // Clean up on error
      await tempDir.delete(recursive: true);
      rethrow;
    }
  }

  /// Download file from GCS using gcloud storage CLI
  Future<void> _downloadFromGCS(String gsPath, String localPath) async {
    // Use gcloud storage cp command (newest, recommended approach)
    final result = await Process.run('gcloud', [
      'storage',
      'cp',
      gsPath,
      localPath,
    ]);

    if (result.exitCode != 0) {
      // Fallback to gsutil if gcloud storage not available
      logger.warning('gcloud storage failed, trying gsutil...');

      final gsutilResult = await Process.run('gsutil', [
        'cp',
        gsPath,
        localPath,
      ]);

      if (gsutilResult.exitCode != 0) {
        throw Exception(
          'Failed to download from GCS: ${gsutilResult.stderr}\n'
          'Make sure gcloud or gsutil is installed and authenticated',
        );
      }
    }

    logger.info('      ✓ Downloaded: ${gsPath.split('/').last}');
  }

  /// Azure login with service principal (matching DevOps script setup)
  Future<void> _azureLogin({
    required String tenantId,
    required String clientId,
    required String clientSecret,
  }) async {
    final result = await Process.run('az', [
      'login',
      '--service-principal',
      '--username',
      clientId,
      '--password',
      clientSecret,
      '--tenant',
      tenantId,
    ]);

    if (result.exitCode != 0) {
      throw Exception('Azure login failed: ${result.stderr}');
    }

    logger.info('✅ Authenticated with Azure');
  }

  /// Set Azure subscription (matching DevOps: az account set)
  Future<void> _setSubscription(String subscriptionId) async {
    final result = await Process.run('az', [
      'account',
      'set',
      '--subscription',
      subscriptionId,
    ]);

    if (result.exitCode != 0) {
      throw Exception('Failed to set subscription: ${result.stderr}');
    }

    logger.info('✅ Subscription set: $subscriptionId');
  }

  /// Get ACR login server (matching DevOps: az acr show)
  Future<String> _getACRLoginServer({
    required String acrName,
    required String resourceGroup,
  }) async {
    final result = await Process.run('az', [
      'acr',
      'show',
      '--name',
      acrName,
      '--resource-group',
      resourceGroup,
      '--query',
      'loginServer',
      '-o',
      'tsv',
    ]);

    if (result.exitCode != 0) {
      throw Exception('Failed to get ACR login server: ${result.stderr}');
    }

    final loginServer = (result.stdout as String).trim();
    logger.info('✅ ACR Login Server: $loginServer');
    return loginServer;
  }

  /// Build on ACR (matching DevOps: az acr build)
  Future<String> _buildOnACR({
    required Directory tempDir,
    required String acrName,
    required FunctionModel function,
  }) async {
    final timestamp = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final imageTag = 'app:$timestamp';

    // Send build started webhook
    await http.post(
      Uri.parse('$webhookBaseUrl/webhooks/create-docker'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'functionId': function.id,
        'status': 'success',
        'logFile': 'Azure ACR build started',
      }),
    );

    final result = await Process.run('az', [
      'acr',
      'build',
      '--registry',
      acrName,
      '--image',
      imageTag,
      '--build-arg',
      'DART_VERSION=${function.runtime ?? "3.2.0"}',
      tempDir.path,
    ]);

    if (result.exitCode != 0) {
      // Send build failure webhook
      await http.post(
        Uri.parse('$webhookBaseUrl/webhooks/create-docker'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'functionId': function.id,
          'status': 'failed',
          'logFile': 'Azure ACR build failed: ${result.stderr}',
        }),
      );

      throw Exception('ACR build failed: ${result.stderr}');
    }

    // Send build success webhook
    await http.post(
      Uri.parse('$webhookBaseUrl/webhooks/create-docker'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'functionId': function.id,
        'status': 'success',
        'logFile': 'Azure ACR build completed: $imageTag',
      }),
    );

    logger.info('✅ ACR build completed: $imageTag');
    return imageTag;
  }

  /// Update App Service with new image (matching DevOps: az webapp config container set)
  Future<String> _updateAppService({
    required String appName,
    required String resourceGroup,
    required String loginServer,
    required String imageTag,
    required FunctionModel function,
  }) async {
    final fullImage = '$loginServer/$imageTag';

    final result = await Process.run('az', [
      'webapp',
      'config',
      'container',
      'set',
      '--name',
      appName,
      '--resource-group',
      resourceGroup,
      '--docker-custom-image-name',
      fullImage,
    ]);

    if (result.exitCode != 0) {
      throw Exception('Failed to update App Service: ${result.stderr}');
    }

    // Get App Service URL
    final urlResult = await Process.run('az', [
      'webapp',
      'show',
      '--name',
      appName,
      '--resource-group',
      resourceGroup,
      '--query',
      'defaultHostName',
      '-o',
      'tsv',
    ]);

    final hostname = (urlResult.stdout as String).trim();
    final endpoint = 'https://$hostname';

    logger.info('✅ App Service updated');
    logger.info('   Image: $fullImage');
    logger.info('   Endpoint: $endpoint');

    return endpoint;
  }

  /// Send deployment webhook
  Future<void> _sendDeploymentWebhook({
    required String functionId,
    required String status,
    String? endpoint,
  }) async {
    try {
      await http.post(
        Uri.parse('$webhookBaseUrl/webhooks/create-deployment'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'functionId': functionId,
          'status': status,
          'endpoint': endpoint,
          'logs': status == 'success'
              ? 'Azure deployment completed successfully'
              : 'Azure deployment failed',
        }),
      );
    } catch (e) {
      logger.warning('Failed to send deployment webhook: $e');
    }
  }
}
