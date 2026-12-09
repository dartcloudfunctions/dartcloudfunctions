import 'dart:math';

String generateSafeUniqueId([int length = 24]) {
  const chars =
      'abcdefghijklmnopqrstuvwxyz0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ';
  final rand = Random.secure();
  return List.generate(
    length,
    (index) => chars[rand.nextInt(chars.length)],
  ).join();
}

// ─── File location ─────────────────────────────────────────────────────────────
// dartcloudfunctions_core/lib/services/unique_id_generate_service.dart
//
// Imported by:
//   integration_service.dart
//   azure_provisioning_service.dart
// ─────────────────────────────────────────────────────────────────────────────

/// Generates a random UUID v4 string (xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx).
///
/// Uses dart:math only — no external package needed.
///
/// The GUID format is required because [IntegrationValidator.validateAzureWifOnboardInput]
/// checks dcfCorrelationId against the pattern:
///   ^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$
///
/// DO NOT change this to a non-hyphenated format — it will break the validator.
String generateSafeUniqueIdUUID([int? _ /* ignored, kept for API compat */]) {
  final rand = Random.secure();

  // Generate 16 random bytes
  final bytes = List<int>.generate(16, (_) => rand.nextInt(256));

  // Set version 4 (random): byte 6 high nibble = 0100
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  // Set variant (RFC 4122): byte 8 high bits = 10xx
  bytes[8] = (bytes[8] & 0x3f) | 0x80;

  // Format as xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx
  String hex(int b) => b.toRadixString(16).padLeft(2, '0');
  final b = bytes.map(hex).toList();

  return '${b[0]}${b[1]}${b[2]}${b[3]}'
      '-${b[4]}${b[5]}'
      '-${b[6]}${b[7]}'
      '-${b[8]}${b[9]}'
      '-${b[10]}${b[11]}${b[12]}${b[13]}${b[14]}${b[15]}';
}
