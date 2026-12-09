import 'package:dartcloudfunctions_api/middleware/auth_middleware.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

void main() {
  group('shouldBypassFirebaseAuth', () {
    test('allows Azure WIF template GET requests', () {
      final request = Request(
        'GET',
        Uri.parse(
          'http://localhost/api/v1/projects/project-123/integrations/azure/wif/template/token-456',
        ),
      );

      expect(shouldBypassFirebaseAuth(request), isTrue);
    });

    test('allows Azure resources template GET requests', () {
      final request = Request(
        'GET',
        Uri.parse(
          'http://localhost/api/v1/projects/project-123/integrations/azure/resources/template/token-456',
        ),
      );

      expect(shouldBypassFirebaseAuth(request), isTrue);
    });

    test('allows Azure WIF template preflight requests', () {
      final request = Request(
        'OPTIONS',
        Uri.parse(
          'http://localhost/api/v1/projects/project-123/integrations/azure/wif/template/token-456',
        ),
      );

      expect(shouldBypassFirebaseAuth(request), isTrue);
    });

    test('does not bypass neighboring Azure WIF routes', () {
      final registerRequest = Request(
        'POST',
        Uri.parse(
          'http://localhost/api/v1/projects/project-123/integrations/azure/wif/register',
        ),
      );
      final verifyRequest = Request(
        'POST',
        Uri.parse(
          'http://localhost/api/v1/projects/project-123/integrations/azure/wif/verify',
        ),
      );
      final templateRootRequest = Request(
        'GET',
        Uri.parse(
          'http://localhost/api/v1/projects/project-123/integrations/azure/wif/template',
        ),
      );
      final resourcesTemplateRootRequest = Request(
        'GET',
        Uri.parse(
          'http://localhost/api/v1/projects/project-123/integrations/azure/resources/template',
        ),
      );
      final resourcesTemplatePostRequest = Request(
        'POST',
        Uri.parse(
          'http://localhost/api/v1/projects/project-123/integrations/azure/resources/template',
        ),
      );

      expect(shouldBypassFirebaseAuth(registerRequest), isFalse);
      expect(shouldBypassFirebaseAuth(verifyRequest), isFalse);
      expect(shouldBypassFirebaseAuth(templateRootRequest), isFalse);
      expect(shouldBypassFirebaseAuth(resourcesTemplateRootRequest), isFalse);
      expect(shouldBypassFirebaseAuth(resourcesTemplatePostRequest), isFalse);
    });

    test(
      'allows public auth bootstrap endpoints even when Authorization is present',
      () {
        for (final path in [
          '/api/v1/auth/signup',
          '/api/v1/auth/login',
          '/api/v1/auth/signin/google',
          '/api/v1/auth/signin/microsoft',
          '/api/v1/auth/signin/github',
          '/api/v1/auth/forgot-password',
          '/api/v1/oauth2/token',
        ]) {
          final request = Request(
            'POST',
            Uri.parse('http://localhost$path'),
            headers: {'Authorization': 'Bearer token'},
          );

          expect(shouldBypassFirebaseAuth(request), isTrue, reason: path);
        }
      },
    );

    test('does not bypass logout', () {
      final request = Request(
        'POST',
        Uri.parse('http://localhost/api/v1/auth/logout'),
        headers: {'Authorization': 'Bearer token'},
      );

      expect(shouldBypassFirebaseAuth(request), isFalse);
    });
  });

  group('requiredOAuth2ScopeForRequest', () {
    test('maps project routes to read and write scopes', () {
      expect(
        requiredOAuth2ScopeForRequest(
          Request(
            'GET',
            Uri.parse('http://localhost/api/v1/projects-list/acme'),
          ),
        ),
        'projects:read',
      );
      expect(
        requiredOAuth2ScopeForRequest(
          Request('POST', Uri.parse('http://localhost/api/v1/create-projects')),
        ),
        'projects:write',
      );
    });

    test('maps function and upload routes to separate scopes', () {
      expect(
        requiredOAuth2ScopeForRequest(
          Request(
            'GET',
            Uri.parse('http://localhost/api/v1/functions/project-1'),
          ),
        ),
        'functions:read',
      );
      expect(
        requiredOAuth2ScopeForRequest(
          Request('POST', Uri.parse('http://localhost/upload/code')),
        ),
        'uploads:write',
      );
    });

    test('maps deployments and integrations before generic project scopes', () {
      expect(
        requiredOAuth2ScopeForRequest(
          Request(
            'POST',
            Uri.parse('http://localhost/api/v1/projects/project-1/deployments'),
          ),
        ),
        'deployments:write',
      );
      expect(
        requiredOAuth2ScopeForRequest(
          Request(
            'GET',
            Uri.parse(
              'http://localhost/api/v1/projects/project-1/integrations',
            ),
          ),
        ),
        'integrations:read',
      );
    });

    test('does not grant OAuth2 access to unrelated account APIs', () {
      expect(
        requiredOAuth2ScopeForRequest(
          Request('GET', Uri.parse('http://localhost/api/v1/users/me')),
        ),
        isNull,
      );
    });
  });
}
