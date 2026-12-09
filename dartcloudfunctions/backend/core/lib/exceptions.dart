/// Custom exceptions for the DCF system.
///
/// This file contains all domain-specific exceptions used in DCF,
/// organized by category for better error handling.

/// Base exception class for all DCF exceptions
abstract class DCFException implements Exception {
  /// Error message
  final String message;

  /// Optional error code
  final String? code;

  /// Optional additional details
  final Map<String, dynamic>? details;

  const DCFException(this.message, {this.code, this.details});

  @override
  String toString() => code != null ? '[$code] $message' : message;
}

//
// Tenant-related exceptions
//

/// Base class for all tenant-related exceptions
abstract class TenantException extends DCFException {
  const TenantException(super.message, {super.code, super.details});
}

/// Exception thrown when a tenant ID is invalid
class InvalidTenantIdException extends TenantException {
  const InvalidTenantIdException(String message)
    : super(message, code: 'INVALID_TENANT_ID');
}

/// Exception thrown when a tenant is not found
class TenantNotFoundException extends TenantException {
  const TenantNotFoundException(String message)
    : super(message, code: 'TENANT_NOT_FOUND');
}

/// Exception thrown when a tenant already exists
class TenantAlreadyExistsException extends TenantException {
  const TenantAlreadyExistsException(String message)
    : super(message, code: 'TENANT_ALREADY_EXISTS');
}

/// Exception thrown when a tenant's email is invalid
class InvalidEmailException extends TenantException {
  const InvalidEmailException(String message)
    : super(message, code: 'INVALID_EMAIL');
}

/// Exception thrown when a user ID is invalid
class InvalidUserIdException extends TenantException {
  const InvalidUserIdException(String message)
    : super(message, code: 'INVALID_USER_ID');
}

/// Exception thrown when a user is not found
class UserNotFoundException extends DCFException {
  UserNotFoundException(String message, {String? code})
    : super(message, code: code ?? 'USER_NOT_FOUND');
}

/// Exception thrown when trying to create a user that already exists
class UserAlreadyExistsException extends DCFException {
  UserAlreadyExistsException(String message, {String? code})
    : super(message, code: code ?? 'USER_ALREADY_EXISTS');
}

//
// Subscription-related exceptions
//

/// Base class for all subscription-related exceptions
abstract class SubscriptionException extends DCFException {
  const SubscriptionException(super.message, {super.code, super.details});
}

/// Exception thrown when a subscription is inactive
class InactiveSubscriptionException extends SubscriptionException {
  const InactiveSubscriptionException(String message)
    : super(message, code: 'INACTIVE_SUBSCRIPTION');
}

/// Exception thrown when a subscription limit is reached
class SubscriptionLimitException extends SubscriptionException {
  const SubscriptionLimitException(
    String message, {
    Map<String, dynamic>? details,
  }) : super(message, code: 'SUBSCRIPTION_LIMIT', details: details);
}

/// Exception thrown when a feature is not included in the subscription
class FeatureNotIncludedException extends SubscriptionException {
  const FeatureNotIncludedException(String message)
    : super(message, code: 'FEATURE_NOT_INCLUDED');
}

/// Exception thrown when a payment fails
class PaymentFailedException extends SubscriptionException {
  const PaymentFailedException(String message, {Map<String, dynamic>? details})
    : super(message, code: 'PAYMENT_FAILED', details: details);
}

//
// Authentication and authorization exceptions
//

/// Base class for all auth-related exceptions
abstract class AuthException extends DCFException {
  const AuthException(super.message, {super.code, super.details});
}

/// Exception thrown when authentication fails
class AuthenticationException extends AuthException {
  const AuthenticationException(String message)
    : super(message, code: 'AUTHENTICATION_FAILED');
}

/// Exception thrown when a user is not authorized
class AuthorizationException extends AuthException {
  const AuthorizationException(String message)
    : super(message, code: 'AUTHORIZATION_FAILED');
}

/// Exception thrown when an API key is invalid
class InvalidApiKeyException extends AuthException {
  const InvalidApiKeyException(String message)
    : super(message, code: 'INVALID_API_KEY');
}

/// Exception thrown when a token is invalid or expired
class InvalidTokenException extends AuthException {
  const InvalidTokenException(String message)
    : super(message, code: 'INVALID_TOKEN');
}

/// Exception thrown when a request is unauthorized
class UnauthorizedException extends AuthException {
  const UnauthorizedException(String message)
    : super(message, code: 'UNAUTHORIZED');
}

//
// Billing exceptions
//

/// Exception thrown when billing operations fail
class BillingException extends DCFException {
  BillingException(super.message, {super.code});
}

/// Exception thrown when billing feature is not available
class BillingNotAvailableException extends BillingException {
  BillingNotAvailableException(super.message, {super.code});
}

/// Exception thrown when payment processing fails
class PaymentProcessingException extends BillingException {
  PaymentProcessingException(super.message, {super.code});
}

//
// Project-related exceptions
//

class ProjectException extends DCFException {
  ProjectException(String message, {String? code}) : super(message, code: code);
}

class ProjectNotFoundException extends ProjectException {
  ProjectNotFoundException(String message)
    : super(message, code: 'PROJECT_NOT_FOUND');
}

class ProjectAlreadyExistsException extends ProjectException {
  ProjectAlreadyExistsException(String message)
    : super(message, code: 'PROJECT_ALREADY_EXISTS');
}

class ProjectValidationException extends ProjectException {
  ProjectValidationException(String message)
    : super(message, code: 'PROJECT_VALIDATION_ERROR');
}

//
// User invitation exceptions
//

class InvitationException extends DCFException {
  InvitationException(String message, {String? code})
    : super(message, code: code);
}

class InvitationNotFoundException extends InvitationException {
  InvitationNotFoundException(String message)
    : super(message, code: 'INVITATION_NOT_FOUND');
}

class InvitationExpiredException extends InvitationException {
  InvitationExpiredException(String message)
    : super(message, code: 'INVITATION_EXPIRED');
}

class InvitationAlreadyAcceptedException extends InvitationException {
  InvitationAlreadyAcceptedException(String message)
    : super(message, code: 'INVITATION_ALREADY_ACCEPTED');
}

//
// Organization exceptions
//

class OrganizationException extends DCFException {
  OrganizationException(String message, {String? code})
    : super(message, code: code);
}

class OrganizationNotFoundException extends OrganizationException {
  OrganizationNotFoundException(String message)
    : super(message, code: 'ORGANIZATION_NOT_FOUND');
}

class OrganizationAlreadyExistsException extends OrganizationException {
  OrganizationAlreadyExistsException(String message)
    : super(message, code: 'ORGANIZATION_ALREADY_EXISTS');
}
