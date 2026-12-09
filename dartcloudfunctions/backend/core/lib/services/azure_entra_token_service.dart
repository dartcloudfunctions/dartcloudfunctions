import 'dart:io';

import 'package:ds_standard_features/ds_standard_features.dart' as http;
import 'package:entra_id_dart_auth_sdk/entra_id_dart_auth_sdk.dart';

class AzureEntraTokenService {
  static const String armScope = 'https://management.azure.com/.default';
  static const String graphScope = 'https://graph.microsoft.com/.default';
  static const String storageScope = 'https://storage.azure.com/.default';
  static const String defaultClientAssertionType =
      EntraIdClientCredentialRequest.defaultClientAssertionType;

  static const String _defaultFederatedTokenFile =
      '/var/run/secrets/azure/tokens/azure-federated-token';

  final http.Client httpClient;
  final String authorityHost;

  AzureEntraTokenService({http.Client? httpClient, String? authorityHost})
    : httpClient = httpClient ?? http.Client(),
      authorityHost =
          (authorityHost ??
                  Platform.environment['AZURE_AUTHORITY_HOST'] ??
                  'https://login.microsoftonline.com')
              .trim();

  Future<String> resolveFederatedToken({String? overrideToken}) async {
    final inlineToken = (overrideToken ?? '').trim();
    if (inlineToken.isNotEmpty) {
      return inlineToken;
    }

    final tokenFilePath =
        (Platform.environment['AZURE_FEDERATED_TOKEN_FILE'] ?? '').trim();
    final tokenFile = File(
      tokenFilePath.isEmpty ? _defaultFederatedTokenFile : tokenFilePath,
    );

    if (await tokenFile.exists()) {
      return (await tokenFile.readAsString()).trim();
    }

    final envToken = (Platform.environment['AZURE_FEDERATED_TOKEN'] ?? '')
        .trim();
    if (envToken.isNotEmpty) {
      return envToken;
    }

    throw Exception(
      'Azure federated token not available. Ensure the projected ServiceAccountToken is mounted with audience "api://AzureADTokenExchange".',
    );
  }

  Future<String> acquireArmToken({
    required String tenantId,
    required String clientId,
    String? federatedToken,
  }) {
    return acquireTokenWithAssertion(
      tenantId: tenantId,
      clientId: clientId,
      clientAssertion: federatedToken,
      scopes: const [armScope],
    );
  }

  Future<String> acquireGraphToken({
    required String tenantId,
    required String clientId,
    String? federatedToken,
  }) {
    return acquireTokenWithAssertion(
      tenantId: tenantId,
      clientId: clientId,
      clientAssertion: federatedToken,
      scopes: const [graphScope],
    );
  }

  Future<String> acquireTokenWithSecret({
    required String tenantId,
    required String clientId,
    required String clientSecret,
    required List<String> scopes,
  }) async {
    return _acquireToken(
      tenantId: tenantId,
      clientId: clientId,
      credential: clientSecret,
      credentialType: CredentialType.secret,
      scopes: scopes,
    );
  }

  Future<String> acquireTokenWithAssertion({
    required String tenantId,
    required String clientId,
    String? clientAssertion,
    required List<String> scopes,
    String clientAssertionType = defaultClientAssertionType,
  }) async {
    final resolvedAssertion = await resolveFederatedToken(
      overrideToken: clientAssertion,
    );

    return _acquireToken(
      tenantId: tenantId,
      clientId: clientId,
      credential: resolvedAssertion,
      credentialType: CredentialType.assertion,
      scopes: scopes,
      clientAssertionType: clientAssertionType,
    );
  }

  Future<String> _acquireToken({
    required String tenantId,
    required String clientId,
    required String credential,
    required CredentialType credentialType,
    required List<String> scopes,
    String clientAssertionType = defaultClientAssertionType,
  }) async {
    final normalizedClientId = clientId.trim();
    if (normalizedClientId.isEmpty) {
      throw Exception('Azure client ID is required for this token exchange.');
    }
    final authority = '$authorityHost/${tenantId.trim()}';

    try {
      final app = EntraIdConfidentialClientApplication(
        clientId: normalizedClientId,
        authority: authority,
        credential: credential,
        credentialType: credentialType,
        scopes: scopes,
        clientAssertionType: clientAssertionType,
        httpClient: httpClient,
      );

      final response = await app.acquireToken();
      final accessToken = response['access_token']?.toString().trim() ?? '';
      if (accessToken.isEmpty) {
        throw Exception(
          'Azure token endpoint succeeded but no access_token was returned.',
        );
      }
      return accessToken;
    } catch (error) {
      throw Exception(_mapAzureTokenError(error.toString()));
    }
  }

  String _mapAzureTokenError(String rawError) {
    final error = rawError.replaceFirst('Exception: ', '').trim();

    if (error.contains('AADSTS700016') ||
        error.toLowerCase().contains('service principal')) {
      return 'Enterprise app missing in tenant. Re-run the DCF bootstrap ARM template.';
    }
    if (error.contains('AADSTS7000215') ||
        error.toLowerCase().contains('invalid client')) {
      return 'Azure client authentication failed. Check the configured client ID and credentials.';
    }
    if (error.contains('AADSTS7000222') ||
        error.toLowerCase().contains('client secret')) {
      return 'Azure client secret is invalid or expired.';
    }
    if (error.contains('AADSTS700024') ||
        error.toLowerCase().contains('client assertion')) {
      return 'Azure federated client assertion was rejected. Verify the federated credential configuration.';
    }
    if (error.isEmpty) {
      return 'Azure authentication failed.';
    }
    return error;
  }
}
