import 'dart:math' as math;
import 'package:firebase_dart_admin_auth_sdk/firebase_dart_admin_auth_sdk.dart';

import 'package:ds_standard_features/ds_standard_features.dart' as LOGGING;

/// Service Accounts:
/// - Development: flux-gsa-dcf-dev@aortem-prod.iam.gserviceaccount.com
/// - Production:  flux-gsa-dartcloudfunctions@aortem-prod.iam.gserviceaccount.com
class FirebaseInitializer {
  static Future<void> initialize({
    required String firebaseProjectId,
    required String targetServiceAccountEmail,
  }) async {
    int retryCount = 0;
    const int maxRetries = 5;

    List<String> errors = [];

    final logger = LOGGING.Logger('FirebaseInitializer');

    logger.info('Using server credentials via: $targetServiceAccountEmail');
    logger.info('Firebase Project: $firebaseProjectId');

    while (retryCount < maxRetries) {
      try {
        logger.info(
          'Attempting Firebase initialization (attempt ${retryCount + 1}/$maxRetries)',
        );

        await FirebaseApp.initializeAppWithServerCredentials(
          firebaseProjectId: firebaseProjectId,
          targetServiceAccount: targetServiceAccountEmail,
        );

        try {
          FirebaseApp.instance.getAuth();
          logger.info(
            'Firebase Auth initialized successfully with server credentials',
          );
        } catch (e, stack) {
          logger.severe('Firebase getAuth() failed: $e', e, stack);
        }

        return; // Exit on success
      } catch (e, stack) {
        final message = 'Attempt ${retryCount + 1} failed: $e';
        errors.add(message);
        logger.warning(message);
        retryCount++;

        if (retryCount >= maxRetries) {
          final errorMsg =
              '''
            ✗ Firebase initialization failed after $retryCount attempts:
            ${errors.join('\n')}
            ''';
          logger.severe(errorMsg, e, stack);
          throw Exception(errorMsg);
        }

        await Future.delayed(
          Duration(
            seconds: math.pow(2, retryCount).toInt(),
          ), // Exponential backoff
        );
      }
    }
  }
}
