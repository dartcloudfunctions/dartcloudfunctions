/// Standard success response
Map<String, dynamic> successResponse({required dynamic data, String? message}) {
  return {
    'status': 'success',
    'data': data,
    if (message != null) 'message': message,
  };
}

/// Standard error response (for server or business logic errors)
Map<String, dynamic> errorResponse({
  required String code,
  required String message,
  Map<String, dynamic>? meta,
}) {
  return {
    'status': 'error',
    'error': {'code': code, 'message': message, if (meta != null) ...meta},
  };
}

/// Validation error response (e.g., missing fields, invalid input)
Map<String, dynamic> validationErrorResponse({
  required Map<String, String> fields,
}) {
  return {
    'status': 'fail',
    'error': {
      'code': 'VALIDATION_ERROR',
      'message': 'Validation failed',
      'fields': fields,
    },
  };
}
