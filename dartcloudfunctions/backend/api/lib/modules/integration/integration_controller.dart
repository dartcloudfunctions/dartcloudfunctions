import 'dart:convert';
import 'dart:io';

import 'package:dartcloudfunctions_api/modules/integration/gcp_wif_remediation.dart';
import 'package:dartcloudfunctions_api/modules/entitlements/dcf_entitlement_service.dart';
import 'package:dartcloudfunctions_api/modules/integration/integration_service.dart';
import 'package:dartcloudfunctions_api/modules/integration/integration_validator.dart';
import 'package:dartcloudfunctions_core/services/aws_oidc_service.dart';

import 'package:ds_standard_features/ds_standard_features.dart' show MediaType;
import 'package:mime/mime.dart';
import 'package:shelf/shelf.dart';

class IntegrationController {
  final IntegrationService service;
  final AwsOidcService awsOidcService;

  IntegrationController(this.service, this.awsOidcService);

  // ── Connect (GCP / AWS / Azure legacy + Azure WIF shortcut) ──────────────
  Future<Response> integrateProject(
    Request req,
    String projectId,
    String provider,
  ) async {
    try {
      final providerAccessError = _ensureProviderAllowed(req, provider);
      if (providerAccessError != null) return providerAccessError;

      final contentType = req.headers['content-type'] ?? '';
      Map<String, dynamic> body;
      if (contentType.contains('multipart/form-data')) {
        body = await _parseMultipart(req);
      } else {
        body = await _parseJson(req) ?? {};
        if (body.isEmpty)
          return _err(400, 'Request body is empty or invalid JSON');
      }
      final integration = await service.integrateProject(
        projectId,
        provider,
        body,
      );
      return _ok({
        'success': true,
        'message': '${provider.toUpperCase()} integration successful',
        'integration': integration.toJson(),
      });
    } on ArgumentError catch (e) {
      return _err(400, e.message);
    } on Exception catch (e) {
      return _err(500, _msg(e));
    } catch (e) {
      return _err(500, 'Unexpected error: $e');
    }
  }

  // ── List ──────────────────────────────────────────────────────────────────
  Future<Response> listIntegrations(Request req, String projectId) async {
    try {
      final list = await service.repository.getIntegrationsByProject(projectId);
      return _ok({
        'success': true,
        'project_id': projectId,
        'integrations': list.map((i) => i.toJson()).toList(),
      });
    } on Exception catch (e) {
      return _err(500, _msg(e));
    } catch (e) {
      return _err(500, 'Unexpected error: $e');
    }
  }

  // ── Disconnect ────────────────────────────────────────────────────────────
  Future<Response> disconnectIntegration(
    Request req,
    String projectId,
    String provider,
  ) async {
    try {
      final existing = await service.findIntegration(projectId, provider);
      if (existing == null) {
        return _err(
          404,
          'No $provider integration found for project "$projectId"',
        );
      }

      final result = await service.disconnectIntegration(projectId, provider);

      return _ok({
        'success': true,
        'message': '${provider.toUpperCase()} integration disconnected',
        ...result,
      });
    } on ArgumentError catch (e) {
      return _err(400, e.message);
    } on Exception catch (e) {
      return _err(500, _msg(e));
    } catch (e) {
      return _err(500, 'Unexpected error: $e');
    }
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Azure WIF Step 1 — Register (generate dcfCorrelationId + portal URL)
  // ═══════════════════════════════════════════════════════════════════════════

  Future<Response> registerAzureWif(Request req, String projectId) async {
    try {
      final providerAccessError = _ensureProviderAllowed(req, 'azure');
      if (providerAccessError != null) return providerAccessError;

      final body = await _parseJson(req);
      if (body == null || body.isEmpty) {
        return _err(400, 'Request body is empty or invalid JSON');
      }

      final result = await service.registerAzureWif(
        projectId,
        body,
        publicApiBaseUrl: _resolvePublicApiBaseUrl(req),
      );

      return _ok({
        'success': true,
        'message':
            'Azure WIF registration initiated. Open the portalUrl to run the bootstrap ARM template.',
        'dcfCorrelationId': result.dcfCorrelationId,
        'portalUrl': result.portalUrl,
        'templateUrl': result.templateUrl,
        // Returned so the frontend can display the exact values required in the
        // Azure deployment form.
        'armParameters': result.armParameters,
        'integration': result.integration.toJson(),
        'nextStep': {
          'description':
              'Open portalUrl in a browser, sign in with your Azure admin account, '
              'and deploy the prefilled ARM template. Copy the DCF values from '
              'armParameters into the Azure deployment form if prompted. '
              'If you need a manual fallback, download templateUrl and use '
              'Azure Portal\'s "Build your own template in the editor". '
              'Then call the verify endpoint. If you pass an empty body, '
              'the API reuses values saved during register.',
          'verifyEndpoint':
              '/projects/$projectId/integrations/azure/wif/verify',
          'verifyBody': {
            'tenantId': body['tenantId'],
            'clientId': body['clientId'],
            'subscriptionId': body['subscriptionId'],
            'resourceGroupName': body['resourceGroupName'],
            'dcfCorrelationId': result.dcfCorrelationId,
          },
        },
      });
    } on ArgumentError catch (e) {
      return _err(400, e.message);
    } on StateError catch (e) {
      // Thrown when env/URL prerequisites are missing or invalid.
      return _err(500, e.message);
    } on Exception catch (e) {
      return _err(500, _msg(e));
    } catch (e) {
      return _err(500, 'Unexpected error: $e');
    }
  }

  Future<Response> getAzureWifTemplate(
    Request req,
    String projectId,
    String token,
  ) async {
    try {
      final template = await service.getAzureWifBootstrapTemplate(
        projectId,
        token,
      );
      return Response.ok(
        jsonEncode(template),
        headers: {
          'Content-Type': 'application/json',
          'Cache-Control': 'no-store, max-age=0',
        },
      );
    } on ArgumentError catch (e) {
      // Treat unknown/invalid tokens as not found.
      return _err(404, e.message ?? 'Azure bootstrap template not found');
    } on StateError catch (e) {
      final msg = e.message;
      if (msg.contains('expired at')) {
        return _err(410, msg);
      }
      return _err(500, msg);
    } on Exception catch (e) {
      return _err(500, _msg(e));
    } catch (e) {
      return _err(500, 'Unexpected error: $e');
    }
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Azure WIF Step 2 — Verify (WIF token exchange + ARM RG check)
  // ═══════════════════════════════════════════════════════════════════════════

  Future<Response> createAzureResourcesTemplate(
    Request req,
    String projectId,
  ) async {
    try {
      final providerAccessError = _ensureProviderAllowed(req, 'azure');
      if (providerAccessError != null) return providerAccessError;

      final body = await _parseJson(req);
      if (body == null || body.isEmpty) {
        return _err(400, 'Request body is empty or invalid JSON');
      }

      final result = await service.createAzureResourcesTemplate(
        projectId,
        body,
        publicApiBaseUrl: _resolvePublicApiBaseUrl(req),
      );

      return _ok({
        'success': true,
        'message':
            'Azure resources template generated. Open the portalUrl to deploy the required Azure resources in the selected region.',
        'location': result.location,
        'portalUrl': result.portalUrl,
        'templateUrl': result.templateUrl,
        'integration': result.integration.toJson(),
      });
    } on ArgumentError catch (e) {
      return _err(400, e.message);
    } on StateError catch (e) {
      return _err(500, e.message);
    } on Exception catch (e) {
      return _err(500, _msg(e));
    } catch (e) {
      return _err(500, 'Unexpected error: $e');
    }
  }

  Future<Response> getAzureResourcesTemplate(
    Request req,
    String projectId,
    String token,
  ) async {
    try {
      final template = await service.getAzureResourcesTemplate(
        projectId,
        token,
      );
      return Response.ok(
        jsonEncode(template),
        headers: {
          'Content-Type': 'application/json',
          'Cache-Control': 'no-store, max-age=0',
        },
      );
    } on ArgumentError catch (e) {
      return _err(404, e.message ?? 'Azure resources template not found');
    } on StateError catch (e) {
      final msg = e.message;
      if (msg.contains('expired at')) {
        return _err(410, msg);
      }
      return _err(500, msg);
    } on Exception catch (e) {
      return _err(500, _msg(e));
    } catch (e) {
      return _err(500, 'Unexpected error: $e');
    }
  }

  Future<Response> verifyAzureWif(Request req, String projectId) async {
    try {
      final providerAccessError = _ensureProviderAllowed(req, 'azure');
      if (providerAccessError != null) return providerAccessError;

      final body = await _parseJson(req) ?? <String, dynamic>{};

      final result = await service.verifyAzureWifConnection(projectId, body);

      return _ok({
        'success': true,
        'message':
            'Azure WIF connection verified. DCF can now deploy Functions to your tenant.',
        'integration': result.integration.toJson(),
        'details': {
          'subscriptionId': result.subscriptionId,
          'resourceGroup': result.resourceGroup,
          if (result.spObjectId != null)
            'servicePrincipalObjectId': result.spObjectId,
          if (result.lastSuccessfulAction != null)
            'lastSuccessfulAction': result.lastSuccessfulAction,
          'authType': 'workload_identity_federation',
          'note':
              'No client secret was stored. DCF authenticates to Azure using your GKE service account token.',
        },
      });
    } on ArgumentError catch (e) {
      return _err(400, e.message);
    } on Exception catch (e) {
      final msg = _msg(e);
      if (msg.contains('RBAC listing') ||
          msg.contains('Contributor role') ||
          msg.contains('403')) {
        return _err(403, msg);
      }
      if (msg.contains('not found') || msg.contains('404')) {
        return _err(404, msg);
      }
      return _err(500, msg);
    } catch (e) {
      return _err(500, 'Unexpected error: $e');
    }
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // AWS OIDC (WIF) — Setup Commands + Verify
  //
  // GET  /projects/:id/integrations/aws/oidc/setup-commands
  //   Returns the 5-step CLI script the customer runs from their terminal.
  //
  // POST /projects/:id/integrations/aws/oidc/verify
  //   Body: { roleArn, region }
  //   Calls STS AssumeRoleWithWebIdentity to confirm the OIDC trust works.
  // ═══════════════════════════════════════════════════════════════════════════

  Future<Response> verifyAzureResources(Request req, String projectId) async {
    try {
      final providerAccessError = _ensureProviderAllowed(req, 'azure');
      if (providerAccessError != null) return providerAccessError;

      final result = await service.verifyAzureResources(projectId);

      return _ok({
        'success': true,
        'resourcesReady': result.resourcesReady,
        'resources': result.resources,
        'resourceNames': result.resourceNames,
        'integration': result.integration.toJson(),
      });
    } on Exception catch (e) {
      final msg = _msg(e);
      if (msg.contains('Contributor role assignment') || msg.contains('403')) {
        return _err(403, msg);
      }
      if (msg.contains('not found') || msg.contains('404')) {
        return _err(404, msg);
      }
      return _err(500, msg);
    } catch (e) {
      return _err(500, 'Unexpected error: $e');
    }
  }

  Future<Response> getAwsOidcSetupCommands(
    Request req,
    String projectId,
  ) async {
    try {
      final providerAccessError = _ensureProviderAllowed(req, 'aws');
      if (providerAccessError != null) return providerAccessError;

      final roleName = req.url.queryParameters['roleName'] ?? 'dcf-gke-role';
      final policyArn = req.url.queryParameters['policyArn']?.trim();

      final commands = await awsOidcService.generateSetupCommands(
        roleName: roleName,
        policyArn: policyArn?.isEmpty == true ? null : policyArn,
      );

      return _ok({
        'success': true,
        'message':
            'Run these commands in your AWS CLI terminal to set up OIDC federation.',
        'setupCommands': commands,
      });
    } on Exception catch (e) {
      return _err(500, _msg(e));
    } catch (e) {
      return _err(500, 'Unexpected error: $e');
    }
  }

  Future<Response> verifyAwsOidc(Request req, String projectId) async {
    try {
      final providerAccessError = _ensureProviderAllowed(req, 'aws');
      if (providerAccessError != null) return providerAccessError;

      final body = await _parseJson(req);
      if (body == null || body.isEmpty) {
        return _err(400, 'Request body is empty or invalid JSON');
      }

      IntegrationValidator.validateAwsOidcVerifyInput(body);

      final roleArn = body['roleArn'] as String;
      final region = body['region'] as String;

      final result = await awsOidcService.verifyOidcSetup(
        projectId: projectId,
        roleArn: roleArn,
        region: region,
      );

      if (result['success'] == true) {
        return _ok(result);
      } else {
        return _err(400, result['message'] ?? 'AWS OIDC verification failed');
      }
    } on ArgumentError catch (e) {
      return _err(400, e.message);
    } on Exception catch (e) {
      return _err(500, _msg(e));
    } catch (e) {
      return _err(500, 'Unexpected error: $e');
    }
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // GCP WIF (Workload Identity) — Connect + Verify
  //
  // POST /projects/:id/integrations/gcp/wif/connect
  //   Body: {
  //     gcpProjectId,
  //     serviceAccountEmail,
  //     workloadIdentityProjectNumber,
  //     workloadIdentityPool,
  //     workloadIdentityProvider
  //   }
  //   Stores a pending_verification integration row.
  //
  // POST /projects/:id/integrations/gcp/wif/verify
  //   Body: same as connect
  //   Verifies the WI binding by calling GCP APIs with the GKE SA token.
  //
  // POST /projects/:id/integrations/gcp/wif/diagnostics
  //   Body: verify shape + optional bucketName/includeBucketList
  //   Runs the same backend auth chain and returns step-by-step diagnostics.
  // ═══════════════════════════════════════════════════════════════════════════

  Future<Response> connectGcpWif(Request req, String projectId) async {
    try {
      final providerAccessError = _ensureProviderAllowed(req, 'gcp');
      if (providerAccessError != null) return providerAccessError;

      final body = await _parseJson(req);
      if (body == null || body.isEmpty) {
        return _err(400, 'Request body is empty or invalid JSON');
      }

      IntegrationValidator.validateGcpWifInput(body);

      final result = await service.handleGcpWifConnect(projectId, body);
      final setupInstruction = service.buildGcpWifSetupInstructionFromBody(
        body,
      );

      return _ok({
        'success': true,
        'message':
            'GCP Workload Identity integration saved. '
            'Call the verify endpoint to confirm the WI binding is working.',
        'integration': result.toJson(),
        'nextStep': {
          'description': setupInstruction.description,
          'setupCommand': setupInstruction.command,
          'setupRole': setupInstruction.role,
          'setupMember': setupInstruction.member,
          'subject': setupInstruction.subject,
          'verifyEndpoint': '/projects/$projectId/integrations/gcp/wif/verify',
          'verifyBody': {
            'gcpProjectId': body['gcpProjectId'],
            'serviceAccountEmail': body['serviceAccountEmail'],
            'workloadIdentityProjectNumber':
                body['workloadIdentityProjectNumber'],
            'workloadIdentityPool': body['workloadIdentityPool'],
            'workloadIdentityProvider': body['workloadIdentityProvider'],
          },
        },
      });
    } on GcpWifVerificationException catch (e) {
      return _errJson(e.statusCode, e.toResponseJson());
    } on ArgumentError catch (e) {
      return _err(400, e.message);
    } on Exception catch (e) {
      return _err(500, _msg(e));
    } catch (e) {
      return _err(500, 'Unexpected error: $e');
    }
  }

  Future<Response> verifyGcpWif(Request req, String projectId) async {
    try {
      final providerAccessError = _ensureProviderAllowed(req, 'gcp');
      if (providerAccessError != null) return providerAccessError;

      final body = await _parseJson(req);
      if (body == null || body.isEmpty) {
        return _err(400, 'Request body is empty or invalid JSON');
      }

      IntegrationValidator.validateGcpWifInput(body);

      final result = await service.verifyGcpWifConnection(projectId, body);

      return _ok({
        'success': true,
        'message':
            'GCP Workload Identity verified. DCF can now deploy to your GCP project.',
        'integration': result.toJson(),
      });
    } on GcpWifVerificationException catch (e) {
      return _errJson(e.statusCode, e.toResponseJson());
    } on ArgumentError catch (e) {
      return _err(400, e.message);
    } on Exception catch (e) {
      final msg = _msg(e);
      if (msg.contains('403') || msg.contains('permission')) {
        return _err(403, msg);
      }
      if (msg.contains('not found') || msg.contains('404')) {
        return _err(404, msg);
      }
      return _err(500, msg);
    } catch (e) {
      return _err(500, 'Unexpected error: $e');
    }
  }

  // ── Bucket check ──────────────────────────────────────────────────────────
  Future<Response> diagnoseGcpWif(Request req, String projectId) async {
    try {
      final providerAccessError = _ensureProviderAllowed(req, 'gcp');
      if (providerAccessError != null) return providerAccessError;

      final body = await _parseJson(req);
      if (body == null || body.isEmpty) {
        return _err(400, 'Request body is empty or invalid JSON');
      }

      IntegrationValidator.validateGcpWifInput(body);

      final bucketName = body['bucketName']?.toString().trim() ?? '';
      if (bucketName.isNotEmpty) {
        IntegrationValidator.validateBucketName('gcp', bucketName);
      }

      final result = await service.diagnoseGcpWifConnection(projectId, body);
      final statusCode = result.success
          ? 200
          : (result.error?.statusCode ?? 500);
      return _errBody(statusCode, result.toJson());
    } on ArgumentError catch (e) {
      return _err(400, e.message);
    } on Exception catch (e) {
      return _err(500, _msg(e));
    } catch (e) {
      return _err(500, 'Unexpected error: $e');
    }
  }

  Future<Response> checkAwsBucket(Request req, String projectId) =>
      _checkBucket(req, projectId, 'aws');
  Future<Response> validateAwsBucket(Request req, String projectId) =>
      _validateBucket(req, projectId, 'aws');
  Future<Response> checkGcpBucket(Request req, String projectId) =>
      _checkBucket(req, projectId, 'gcp');
  Future<Response> checkAzureBucket(Request req, String projectId) =>
      _checkBucket(req, projectId, 'azure');

  Future<Response> getAwsConfig(Request req, String projectId) async {
    try {
      final providerAccessError = _ensureProviderAllowed(req, 'aws');
      if (providerAccessError != null) return providerAccessError;

      final result = await service.getAwsIntegrationConfig(projectId);
      return _ok({'success': true, ...result.toJson()});
    } on ArgumentError catch (e) {
      return _err(400, e.message);
    } on Exception catch (e) {
      final msg = _msg(e);
      if (msg.toLowerCase().contains('no aws integration found')) {
        return _err(404, msg);
      }
      return _err(500, msg);
    } catch (e) {
      return _err(500, 'Unexpected error: $e');
    }
  }

  Future<Response> getAwsBucketConfig(Request req, String projectId) =>
      _getBucketConfig(req, projectId, 'aws');

  Future<Response> getGcpBucketConfig(Request req, String projectId) =>
      _getBucketConfig(req, projectId, 'gcp');

  Future<Response> getAzureBucketConfig(Request req, String projectId) =>
      _getBucketConfig(req, projectId, 'azure');

  Future<Response> _getBucketConfig(
    Request req,
    String projectId,
    String provider,
  ) async {
    try {
      final providerAccessError = _ensureProviderAllowed(req, provider);
      if (providerAccessError != null) return providerAccessError;

      final result = await service.getBucketConfig(projectId, provider);
      return _ok({'success': true, ...result.toJson()});
    } on ArgumentError catch (e) {
      return _err(400, e.message);
    } on Exception catch (e) {
      final msg = _msg(e);
      if (msg.toLowerCase().contains('no $provider integration found')) {
        return _err(404, msg);
      }
      return _err(500, msg);
    } catch (e) {
      return _err(500, 'Unexpected error: $e');
    }
  }

  Future<Response> _checkBucket(
    Request req,
    String projectId,
    String provider,
  ) async {
    try {
      final providerAccessError = _ensureProviderAllowed(req, provider);
      if (providerAccessError != null) return providerAccessError;

      final bucketName = req.url.queryParameters['bucketName']?.trim() ?? '';
      if (bucketName.isEmpty)
        return _err(400, 'Missing required query parameter: bucketName');
      IntegrationValidator.validateBucketName(provider, bucketName);
      final result = await service.checkBucket(projectId, provider, bucketName);
      return _ok({
        'success': true,
        'provider': provider,
        'bucketName': bucketName,
        'check': result.toJson(),
      });
    } on ArgumentError catch (e) {
      return _err(400, e.message);
    } on Exception catch (e) {
      return _err(500, _msg(e));
    } catch (e) {
      return _err(500, 'Unexpected error: $e');
    }
  }

  Future<Response> _validateBucket(
    Request req,
    String projectId,
    String provider,
  ) async {
    try {
      final providerAccessError = _ensureProviderAllowed(req, provider);
      if (providerAccessError != null) return providerAccessError;

      final body = await _parseJson(req);
      if (body == null) {
        return _err(400, 'Request body is empty or invalid JSON');
      }
      final bucketName = body['bucketName']?.toString().trim() ?? '';
      if (bucketName.isEmpty) {
        return _err(400, 'Missing required field: bucketName');
      }
      IntegrationValidator.validateBucketName(provider, bucketName);

      String? codebuildProject;
      String? ecrRepositoryUri;
      String? lambdaExecutionRoleArn;
      String? awsRegion;
      String? awsRoleArn;
      if (provider == 'aws') {
        codebuildProject =
            body['codebuildProject']?.toString().trim() ??
            body['codebuild_project']?.toString().trim();
        if ((codebuildProject ?? '').isEmpty) {
          return _err(400, 'Missing required field: codebuildProject');
        }
        ecrRepositoryUri =
            body['ecrRepositoryUri']?.toString().trim() ??
            body['ecr_repository_uri']?.toString().trim();
        if ((ecrRepositoryUri ?? '').isEmpty) {
          return _err(400, 'Missing required field: ecrRepositoryUri');
        }
        lambdaExecutionRoleArn =
            body['lambdaExecutionRoleArn']?.toString().trim() ??
            body['lambda_execution_role_arn']?.toString().trim();
        if ((lambdaExecutionRoleArn ?? '').isEmpty) {
          return _err(400, 'Missing required field: lambdaExecutionRoleArn');
        }
        final config = await service.getAwsIntegrationConfig(projectId);
        awsRegion = config.region;
        awsRoleArn = config.roleArn;
        IntegrationValidator.validateAwsDeploymentConfig(
          codebuildProject: codebuildProject!,
          ecrRepositoryUri: ecrRepositoryUri!,
          lambdaExecutionRoleArn: lambdaExecutionRoleArn!,
          region: config.region,
        );
      }

      final result = await service.checkBucket(projectId, provider, bucketName);
      return _ok({
        'success': true,
        'provider': provider,
        'bucketName': bucketName,
        'check': result.toJson(),
        if (provider == 'aws') ...{
          'configured': result.exists && result.accessible,
          'region': awsRegion,
          'roleArn': awsRoleArn,
          'codebuildProject': codebuildProject,
          'ecrRepositoryUri': ecrRepositoryUri,
          'lambdaExecutionRoleArn': lambdaExecutionRoleArn,
        },
      });
    } on ArgumentError catch (e) {
      return _err(400, e.message);
    } on Exception catch (e) {
      return _err(500, _msg(e));
    } catch (e) {
      return _err(500, 'Unexpected error: $e');
    }
  }

  // ── Bucket save ───────────────────────────────────────────────────────────
  Future<Response> saveAwsBucketConfig(Request req, String projectId) =>
      _saveBucket(req, projectId, 'aws');
  Future<Response> saveGcpBucketConfig(Request req, String projectId) =>
      _saveBucket(req, projectId, 'gcp');
  Future<Response> saveAzureBucketConfig(Request req, String projectId) =>
      _saveBucket(req, projectId, 'azure');

  Future<Response> _saveBucket(
    Request req,
    String projectId,
    String provider,
  ) async {
    try {
      final providerAccessError = _ensureProviderAllowed(req, provider);
      if (providerAccessError != null) return providerAccessError;

      final body = await _parseJson(req);
      if (body == null)
        return _err(400, 'Request body is empty or invalid JSON');
      final bucketName = body['bucketName']?.toString().trim() ?? '';
      if (bucketName.isEmpty)
        return _err(400, 'Missing required field: bucketName');
      IntegrationValidator.validateBucketName(provider, bucketName);

      String? region;
      String? artifactRepository;
      String? runtimeTarget;
      String? serviceName;
      String? namespace;
      String? codebuildProject;
      String? ecrRepositoryUri;
      String? lambdaExecutionRoleArn;
      if (provider == 'aws') {
        codebuildProject =
            body['codebuildProject']?.toString().trim() ??
            body['codebuild_project']?.toString().trim();
        if ((codebuildProject ?? '').isEmpty) {
          return _err(400, 'Missing required field: codebuildProject');
        }
        ecrRepositoryUri =
            body['ecrRepositoryUri']?.toString().trim() ??
            body['ecr_repository_uri']?.toString().trim();
        if ((ecrRepositoryUri ?? '').isEmpty) {
          return _err(400, 'Missing required field: ecrRepositoryUri');
        }
        lambdaExecutionRoleArn =
            body['lambdaExecutionRoleArn']?.toString().trim() ??
            body['lambda_execution_role_arn']?.toString().trim();
        if ((lambdaExecutionRoleArn ?? '').isEmpty) {
          return _err(400, 'Missing required field: lambdaExecutionRoleArn');
        }
        final awsConfig = await service.getAwsIntegrationConfig(projectId);
        IntegrationValidator.validateAwsDeploymentConfig(
          codebuildProject: codebuildProject!,
          ecrRepositoryUri: ecrRepositoryUri!,
          lambdaExecutionRoleArn: lambdaExecutionRoleArn!,
          region: awsConfig.region,
        );
      }
      if (provider == 'gcp') {
        region = body['region']?.toString().trim() ?? '';
        artifactRepository =
            body['artifactRepository']?.toString().trim() ?? '';
        final requestedRuntimeTarget =
            body['runtimeTarget']?.toString().trim() ?? '';
        if (requestedRuntimeTarget.isEmpty) {
          return _err(
            400,
            'Missing required field: runtimeTarget',
            extra: {
              'code': 'GCP_RUNTIME_TARGET_REQUIRED',
              'required': ['runtimeTarget'],
            },
          );
        }
        runtimeTarget = requestedRuntimeTarget;
        final normalizedRequestedRuntimeTarget = requestedRuntimeTarget
            .trim()
            .toLowerCase()
            .replaceAll('-', '_');
        if (normalizedRequestedRuntimeTarget == 'gke' &&
            !_entitlementForRequest(req).allowsGcpRuntimeTarget('gke')) {
          return _err(
            403,
            'GKE runtime target is not available for the current subscription plan.',
            extra: {
              'code': 'GCP_GKE_RUNTIME_NOT_ALLOWED_FOR_PLAN',
              'runtimeTarget': 'gke',
            },
          );
        }
        serviceName = body['serviceName']?.toString().trim();
        namespace = body['namespace']?.toString().trim();

        if (region.isEmpty) {
          return _err(400, 'Missing required field: region');
        }
        if (artifactRepository.isEmpty) {
          return _err(400, 'Missing required field: artifactRepository');
        }
        IntegrationValidator.validateGcpDeploymentConfig(
          region: region,
          artifactRepository: artifactRepository,
          runtimeTarget: runtimeTarget,
          serviceName: serviceName,
          namespace: namespace,
        );
      }

      final updated = await service.saveBucketConfig(
        projectId,
        provider,
        bucketName,
        region: region,
        artifactRepository: artifactRepository,
        runtimeTarget: runtimeTarget,
        serviceName: serviceName,
        namespace: namespace,
        codebuildProject: codebuildProject,
        ecrRepositoryUri: ecrRepositoryUri,
        lambdaExecutionRoleArn: lambdaExecutionRoleArn,
      );
      return _ok({
        'success': true,
        'message': 'Bucket configuration saved',
        'integration': updated.toJson(),
      });
    } on ArgumentError catch (e) {
      return _err(400, e.message);
    } on Exception catch (e) {
      return _err(500, _msg(e));
    } catch (e) {
      return _err(500, 'Unexpected error: $e');
    }
  }

  // ── Helpers ───────────────────────────────────────────────────────────────
  Future<Map<String, dynamic>?> _parseJson(Request req) async {
    final s = await req.readAsString();
    if (s.trim().isEmpty) return null;
    try {
      return jsonDecode(s) as Map<String, dynamic>;
    } on FormatException {
      return null;
    }
  }

  Future<Map<String, dynamic>> _parseMultipart(Request req) async {
    final ct = req.headers['content-type'] ?? '';
    final mt = MediaType.parse(ct);
    final boundary = mt.parameters['boundary'];
    if (boundary == null) throw ArgumentError('Missing multipart boundary');
    final parts = <String, dynamic>{};
    final stream = await req
        .read()
        .cast<List<int>>()
        .transform(MimeMultipartTransformer(boundary))
        .toList();
    for (final part in stream) {
      final cd = part.headers['content-disposition'];
      if (cd == null) continue;
      final nm = RegExp(r'name="([^"]+)"').firstMatch(cd)?.group(1);
      if (nm == null) continue;
      if (cd.contains('filename=')) {
        parts[nm] = base64.encode(
          (await part.toList()).expand((x) => x).toList(),
        );
      } else {
        parts[nm] = await part.transform(utf8.decoder).join();
      }
    }
    return parts;
  }

  Response _ok(Map<String, dynamic> body) => Response.ok(
    jsonEncode(body),
    headers: {'Content-Type': 'application/json'},
  );

  Response _errJson(int code, Map<String, dynamic> body) => Response(
    code,
    body: jsonEncode(body),
    headers: {'Content-Type': 'application/json'},
  );

  Response? _ensureProviderAllowed(Request req, String provider) {
    final normalizedProvider = DcfEntitlementService.normalizeProvider(
      provider,
    );
    if (normalizedProvider.isEmpty) {
      return _err(400, 'Invalid provider. Allowed: azure, aws, gcp');
    }

    final entitlement = _entitlementForRequest(req);
    if (entitlement.allowsProvider(normalizedProvider)) {
      return null;
    }

    return _err(
      403,
      '${normalizedProvider.toUpperCase()} integrations are not available for the current subscription plan.',
      extra: {
        'code': 'PROVIDER_NOT_ALLOWED_FOR_PLAN',
        'planType': entitlement.planType,
        'provider': normalizedProvider,
        'allowedProviders': entitlement.allowedProviders,
      },
    );
  }

  DcfPlanEntitlement _entitlementForRequest(Request req) {
    final userContext = req.context['user'] as Map<String, dynamic>?;
    final subscription = userContext?['subscription'];
    final planType = subscription is Map
        ? subscription['plan']?.toString() ?? 'none'
        : 'none';
    final tenantId = userContext?['tenant_id']?.toString();

    return DcfEntitlementService.resolve(
      tenantId: tenantId == null || tenantId.isEmpty ? 'default' : tenantId,
      planType: planType,
    );
  }

  Response _err(int code, Object message, {Map<String, dynamic>? extra}) =>
      Response(
        code,
        body: jsonEncode({
          'success': false,
          'error': message.toString(),
          ...?extra,
        }),
        headers: {'Content-Type': 'application/json'},
      );

  Response _errBody(int code, Map<String, dynamic> body) => Response(
    code,
    body: jsonEncode(body),
    headers: {'Content-Type': 'application/json'},
  );

  String _msg(Exception e) => e.toString().replaceFirst('Exception: ', '');

  String _resolvePublicApiBaseUrl(Request req) {
    final configuredBase =
        (Platform.environment['DCF_PUBLIC_API_BASE_URL'] ?? '').trim();
    if (configuredBase.isNotEmpty) {
      final uri = Uri.tryParse(configuredBase);
      if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
        throw StateError(
          'DCF_PUBLIC_API_BASE_URL must be an absolute URL '
          '(example: https://api.dartcloudfunctions.com).',
        );
      }
      return _origin(uri);
    }

    final forwardedProto = (req.headers['x-forwarded-proto'] ?? '')
        .split(',')
        .first
        .trim();
    final forwardedHost = (req.headers['x-forwarded-host'] ?? '')
        .split(',')
        .first
        .trim();

    final scheme = forwardedProto.isNotEmpty
        ? forwardedProto
        : req.requestedUri.scheme;
    final authority = forwardedHost.isNotEmpty
        ? forwardedHost
        : req.requestedUri.authority;

    if (scheme.isEmpty || authority.isEmpty) {
      throw StateError(
        'Unable to resolve a public API base URL for Azure template links.',
      );
    }

    final uri = Uri.parse('$scheme://$authority');
    return _origin(uri);
  }

  String _origin(Uri uri) => Uri(
    scheme: uri.scheme,
    host: uri.host,
    port: uri.hasPort ? uri.port : null,
  ).toString();
}
