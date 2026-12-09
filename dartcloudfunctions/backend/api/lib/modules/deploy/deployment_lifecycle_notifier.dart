import 'package:dartcloudfunctions_core/entities/function.dart';
import 'package:dartcloudfunctions_core/services/notification_service.dart';

final class DeploymentLifecycleNotifier {
  final NotificationService? _notificationService;
  final String Function()? _appBaseUrlProvider;

  const DeploymentLifecycleNotifier(
    this._notificationService, {
    String Function()? appBaseUrlProvider,
  }) : _appBaseUrlProvider = appBaseUrlProvider;

  Future<void> notifySucceeded({
    required Map<String, dynamic> deployment,
    required FunctionModel? function,
    String? endpoint,
    String? imageRef,
  }) {
    final functionName = _functionName(deployment, function);
    return _send(
      deployment: deployment,
      function: function,
      status: 'succeeded',
      title: 'Deployment succeeded',
      message: 'Deployment succeeded for "$functionName".',
      data: {
        if (_usable(endpoint)) 'endpoint': endpoint!.trim(),
        if (_usable(imageRef)) 'image_ref': imageRef!.trim(),
      },
    );
  }

  Future<void> notifyFailed({
    required Map<String, dynamic> deployment,
    required FunctionModel? function,
    required String failureSummary,
    String? errorCode,
  }) {
    final functionName = _functionName(deployment, function);
    final summary = _trimSummary(failureSummary);
    return _send(
      deployment: deployment,
      function: function,
      status: 'failed',
      title: 'Deployment failed',
      message: summary.isEmpty
          ? 'Deployment failed for "$functionName".'
          : 'Deployment failed for "$functionName": $summary',
      data: {
        if (_usable(errorCode)) 'error_code': errorCode!.trim(),
        if (summary.isNotEmpty) 'failure_summary': summary,
      },
    );
  }

  Future<void> _send({
    required Map<String, dynamic> deployment,
    required FunctionModel? function,
    required String status,
    required String title,
    required String message,
    required Map<String, dynamic> data,
  }) async {
    final service = _notificationService;
    if (service == null) {
      return;
    }

    final tenantId = deployment['tenant_id']?.toString().trim();
    final userId = deployment['requested_by_uid']?.toString().trim();
    if (!_usable(tenantId) || !_usable(userId)) {
      return;
    }

    try {
      await service.sendNotification(
        tenantId: tenantId!,
        userId: userId,
        type: NotifType.function,
        title: title,
        message: message,
        data: {
          'notification_kind': 'deployment_lifecycle',
          'deployment_id': deployment['id']?.toString() ?? '',
          'function_id':
              function?.id ?? deployment['function_id']?.toString() ?? '',
          'function_name': _functionName(deployment, function),
          'project_id': deployment['project_id']?.toString() ?? '',
          'tenant_id': tenantId,
          'provider': deployment['provider']?.toString() ?? '',
          'hosting_model': deployment['hosting_model']?.toString() ?? '',
          'status': status,
          'timestamp': DateTime.now().toUtc().toIso8601String(),
          'deep_link': _deepLink(deployment, function),
          ...data,
        },
      );
    } catch (e) {
      print('[DeployRunner] Failed to send lifecycle notification: $e');
    }
  }

  String _deepLink(Map<String, dynamic> deployment, FunctionModel? function) {
    final baseUrl = (_appBaseUrlProvider?.call() ?? '').trim();
    final path = Uri(
      path: '/enterprise',
      queryParameters: {
        if (_usable(function?.id)) 'functionId': function!.id,
        if (_usable(deployment['id']?.toString()))
          'deploymentId': deployment['id'].toString(),
      },
    ).toString();

    if (baseUrl.isEmpty) {
      return path;
    }
    return '${baseUrl.replaceFirst(RegExp(r'/+$'), '')}$path';
  }

  String _functionName(
    Map<String, dynamic> deployment,
    FunctionModel? function,
  ) {
    final value = function?.name.trim().isNotEmpty == true
        ? function!.name.trim()
        : deployment['function_id']?.toString().trim();
    return _usable(value) ? value! : 'function';
  }
}

bool _usable(String? value) => value != null && value.trim().isNotEmpty;

String _trimSummary(String value, {int maxLength = 220}) {
  final normalized = value.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (normalized.length <= maxLength) {
    return normalized;
  }
  return '${normalized.substring(0, maxLength - 3)}...';
}
