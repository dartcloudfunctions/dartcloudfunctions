// lib/modules/sandbox/fixtures/sandbox_fixtures.dart

class SandboxFixtures {
  /// Realistic Project Names
  static const List<String> projectNames = [
    'E-Commerce Backend',
    'Payment Gateway Integration',
    'IoT Data Stream',
    'User Auth Service',
    'Legacy API Wrapper',
  ];

  /// Realistic Function Templates linked to projects
  static const List<Map<String, dynamic>> functionTemplates = [
    {
      'name': 'process-payment',
      'description': 'Handles Stripe webhook events and updates order status.',
      'codeFile': '''
import 'package:shelf/shelf.dart';

Response handleRequest(Request request) {
  return Response.ok('Payment Processed');
}
''',
      'status': 'healthy',
      'access': 'public',
    },
    {
      'name': 'resize-image',
      'description':
          'Triggers on bucket upload to resize images for thumbnails.',
      'codeFile': '// Image resizing logic using image package...',
      'status': 'deployed',
      'access': 'private',
    },
    {
      'name': 'send-welcome-email',
      'description': 'Sends welcome email via SendGrid on new user signup.',
      'codeFile': '// Email sending logic...',
      'status': 'building',
      'access': 'private',
    },
    {
      'name': 'generate-pdf-invoice',
      'description': 'Generates PDF invoice from JSON order data.',
      'codeFile': '// PDF generation logic...',
      'status': 'build_failed',
      'access': 'public',
    },
    {
      'name': 'daily-cleanup-job',
      'description': 'Scheduled job to clean up temp files.',
      'codeFile': '// Cleanup logic...',
      'status': 'draft',
      'access': 'private',
    },
  ];

  static Map<String, dynamic> getRandomFunction(int index) {
    return functionTemplates[index % functionTemplates.length];
  }

  static String getRandomProject(int index) {
    return projectNames[index % projectNames.length];
  }
}
