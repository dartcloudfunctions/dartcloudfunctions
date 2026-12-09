import 'dart:convert';
import 'package:ds_standard_features/ds_standard_features.dart' as http;

/// Service for sending emails via Brevo
class BrevoEmailService {
  final String apiKey;
  final String baseUrl;

  BrevoEmailService({
    required this.apiKey,
    this.baseUrl = 'https://api.brevo.com/v3',
  });

  /// Send invite email to a new user
  Future<void> sendInviteEmail({
    required String recipientEmail,
    required String inviterName,
    required String organizationName,
    required String role,
    required String inviteLink,
    required DateTime expiresAt,
  }) async {
    final roleDisplay = _getRoleDisplay(role);
    final expiryDays = expiresAt.difference(DateTime.now()).inDays;

    final emailBody =
        '''
<!DOCTYPE html>
<html>
<head>
  <style>
    body { font-family: Arial, sans-serif; line-height: 1.6; color: #333; }
    .container { max-width: 600px; margin: 0 auto; padding: 20px; }
    .header { background: #4F46E5; color: white; padding: 30px; text-align: center; border-radius: 8px 8px 0 0; }
    .content { background: #f9fafb; padding: 30px; border-radius: 0 0 8px 8px; }
    .button { display: inline-block; background: #4F46E5; color: white !important; padding: 12px 30px; text-decoration: none; border-radius: 6px; margin: 20px 0; }
    .info-box { background: white; padding: 15px; border-left: 4px solid #4F46E5; margin: 20px 0; }
    .footer { text-align: center; margin-top: 30px; color: #6b7280; font-size: 12px; }
  </style>
</head>
<body>
  <div class="container">
    <div class="header">
      <h1>You've Been Invited! 🎉</h1>
    </div>
    <div class="content">
      <p>Hi there!</p>
      
      <p><strong>$inviterName</strong> has invited you to join <strong>$organizationName</strong> on DartCloudFunctions.</p>
      
      <div class="info-box">
        <p><strong>Your Role:</strong> $roleDisplay</p>
        <p><strong>Organization:</strong> $organizationName</p>
      </div>

      <p>Click the button below to accept your invitation and set up your account:</p>
      
      <center>
        <a href="$inviteLink" class="button">Accept Invitation</a>
      </center>

      <p style="margin-top: 30px;">Or copy and paste this link into your browser:</p>
      <p style="word-break: break-all; background: #e5e7eb; padding: 10px; border-radius: 4px;">$inviteLink</p>

      <p style="margin-top: 30px; color: #ef4444;"><strong>⏰ This invitation expires in $expiryDays days.</strong></p>

      <p>If you didn't expect this invitation, you can safely ignore this email.</p>
    </div>
    <div class="footer">
      <p>© ${DateTime.now().year} DartCloudFunctions. All rights reserved.</p>
    </div>
  </div>
</body>
</html>
''';

    await _sendEmail(
      to: recipientEmail,
      subject: 'You\'ve been invited to join $organizationName',
      htmlBody: emailBody,
    );
  }

  /// Send welcome email after user accepts invite
  Future<void> sendWelcomeEmail({
    required String recipientEmail,
    required String userName,
    required String organizationName,
  }) async {
    final emailBody =
        '''
<!DOCTYPE html>
<html>
<head>
  <style>
    body { font-family: Arial, sans-serif; line-height: 1.6; color: #333; }
    .container { max-width: 600px; margin: 0 auto; padding: 20px; }
    .header { background: #10b981; color: white; padding: 30px; text-align: center; border-radius: 8px 8px 0 0; }
    .content { background: #f9fafb; padding: 30px; border-radius: 0 0 8px 8px; }
  </style>
</head>
<body>
  <div class="container">
    <div class="header">
      <h1>Welcome to DartCloudFunctions! 🚀</h1>
    </div>
    <div class="content">
      <p>Hi $userName,</p>
      
      <p>Your account has been successfully activated! You're now a member of <strong>$organizationName</strong>.</p>
      
      <p>You can now:</p>
      <ul>
        <li>Access your organization's dashboard</li>
        <li>Create and manage projects</li>
        <li>Deploy cloud functions</li>
        <li>Collaborate with your team</li>
      </ul>

      <p style="margin-top: 30px;">
        <a href="https://app.dartcloudfunctions.com/login" style="display: inline-block; background: #10b981; color: white; padding: 12px 30px; text-decoration: none; border-radius: 6px;">Go to Dashboard</a>
      </p>
    </div>
  </div>
</body>
</html>
''';

    await _sendEmail(
      to: recipientEmail,
      subject: 'Welcome to DartCloudFunctions',
      htmlBody: emailBody,
    );
  }

  /// Send enterprise contact-sales notification to the configured inbox.
  Future<void> sendEnterpriseLeadEmail({
    required String recipientEmail,
    String? firstName,
    String? lastName,
    required String fullName,
    required String organization,
    required String email,
    String? phone,
    required String companySize,
    String? industry,
    String? useCase,
    String? timeline,
    String? message,
  }) async {
    final safeFullName = _escapeHtml(fullName);
    final safeOrganization = _escapeHtml(organization);
    final safeEmail = _escapeHtml(email);
    final safeCompanySize = _escapeHtml(companySize);
    final safeMessage = _escapeOptional(message) ?? 'No message provided.';
    final details = <String>[
      _buildInfoRow('Full Name', safeFullName),
      if (_escapeOptional(firstName) case final safeFirstName?)
        _buildInfoRow('First Name', safeFirstName),
      if (_escapeOptional(lastName) case final safeLastName?)
        _buildInfoRow('Last Name', safeLastName),
      _buildInfoRow('Organization', safeOrganization),
      _buildInfoRow('Email', safeEmail),
      if (_escapeOptional(phone) case final safePhone?)
        _buildInfoRow('Phone', safePhone),
      _buildInfoRow('Company Size', safeCompanySize),
      if (_escapeOptional(industry) case final safeIndustry?)
        _buildInfoRow('Industry', safeIndustry),
      if (_escapeOptional(useCase) case final safeUseCase?)
        _buildInfoRow('Use Case', safeUseCase),
      if (_escapeOptional(timeline) case final safeTimeline?)
        _buildInfoRow('Timeline', safeTimeline),
    ].join('\n');

    final emailBody =
        '''
<!DOCTYPE html>
<html>
<head>
  <style>
    body { font-family: Arial, sans-serif; line-height: 1.6; color: #333; }
    .container { max-width: 600px; margin: 0 auto; padding: 20px; }
    .header { background: #1f2937; color: white; padding: 24px; text-align: center; border-radius: 8px 8px 0 0; }
    .content { background: #f9fafb; padding: 24px; border-radius: 0 0 8px 8px; }
    .row { margin-bottom: 12px; }
    .label { font-weight: bold; }
    .message-box { background: white; border: 1px solid #e5e7eb; border-radius: 6px; padding: 16px; margin-top: 16px; white-space: pre-wrap; }
  </style>
</head>
<body>
  <div class="container">
    <div class="header">
      <h1>New Enterprise Contact Submission</h1>
    </div>
    <div class="content">
      $details
      <div class="label">Message:</div>
      <div class="message-box">$safeMessage</div>
    </div>
  </div>
</body>
</html>
''';

    await _sendEmail(
      to: recipientEmail,
      subject: 'Enterprise contact form submission',
      htmlBody: emailBody,
      replyToEmail: email,
      replyToName: fullName,
    );
  }

  Future<void> sendProductNotificationEmail({
    required String recipientEmail,
    required String title,
    required String message,
  }) async {
    final safeTitle = _escapeHtml(title);
    final safeMessage = _escapeHtml(message);
    final emailBody =
        '''
<!DOCTYPE html>
<html>
<head>
  <style>
    body { font-family: Arial, sans-serif; line-height: 1.6; color: #333; }
    .container { max-width: 600px; margin: 0 auto; padding: 20px; }
    .header { background: #111827; color: white; padding: 24px; text-align: center; border-radius: 8px 8px 0 0; }
    .content { background: #f9fafb; padding: 24px; border-radius: 0 0 8px 8px; }
    .message-box { background: white; border: 1px solid #e5e7eb; border-radius: 6px; padding: 16px; margin-top: 16px; white-space: pre-wrap; }
  </style>
</head>
<body>
  <div class="container">
    <div class="header">
      <h1>$safeTitle</h1>
    </div>
    <div class="content">
      <p>DartCloudFunctions notification</p>
      <div class="message-box">$safeMessage</div>
    </div>
  </div>
</body>
</html>
''';

    await _sendEmail(to: recipientEmail, subject: title, htmlBody: emailBody);
  }

  /// Core email sending function via Brevo API
  Future<void> _sendEmail({
    required String to,
    required String subject,
    required String htmlBody,
    String? replyToEmail,
    String? replyToName,
  }) async {
    try {
      final payload = <String, dynamic>{
        "sender": {
          "name": "DartCloudFunctions",
          "email": "noreply@dartcloudfunctions.com",
        },
        "to": [
          {"email": to},
        ],
        "subject": subject,
        "htmlContent": htmlBody,
      };

      if (replyToEmail != null && replyToEmail.trim().isNotEmpty) {
        payload["replyTo"] = {
          "email": replyToEmail.trim(),
          if (replyToName != null && replyToName.trim().isNotEmpty)
            "name": replyToName.trim(),
        };
      }

      final response = await http.post(
        Uri.parse('https://api.brevo.com/v3/smtp/email'),
        headers: {
          'api-key': apiKey,
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: jsonEncode(payload),
      );

      if (response.statusCode != 200 && response.statusCode != 201) {
        throw Exception(
          'Brevo API error: ${response.statusCode} - ${response.body}',
        );
      }

      print('✅ Email sent to $to via Brevo');
    } catch (e) {
      print('❌ Brevo email error: $e');
      throw Exception('Failed to send email: $e');
    }
  }

  String _buildInfoRow(String label, String value) {
    return '<div class="row"><span class="label">$label:</span> $value</div>';
  }

  String _escapeHtml(String value) {
    return const HtmlEscape(HtmlEscapeMode.element).convert(value.trim());
  }

  String? _escapeOptional(String? value) {
    if (value == null || value.trim().isEmpty) {
      return null;
    }

    return _escapeHtml(value);
  }

  String _getRoleDisplay(String role) {
    switch (role) {
      case 'owner':
        return 'Owner - Full access including billing';
      case 'admin':
        return 'Admin - Full access except billing';
      case 'editor':
        return 'Editor - Can create and edit data';
      case 'viewer':
        return 'Viewer - Read-only access';
      default:
        return role;
    }
  }
}
