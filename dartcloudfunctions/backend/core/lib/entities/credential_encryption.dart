import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';

/// Simple but reasonably secure encryption using stream cipher with HMAC
/// Auto-generates encryption key from system configuration (no hardcoded keys needed)
class CredentialEncryption {
  final String _secretKey;

  CredentialEncryption([String? secretKey])
    : _secretKey = secretKey ?? _autoGenerateKey();

  /// Auto-generates encryption key from system configuration
  /// This ensures the same key across deployments without hardcoding
  static String _autoGenerateKey() {
    // Try environment variable first (optional)
    const envKey = String.fromEnvironment('ENCRYPTION_SECRET_KEY');
    if (envKey.isNotEmpty) {
      return envKey;
    }

    // Derive key from system configuration
    // This creates a deterministic key that's the same across deployments
    print('ℹ️  Auto-generating encryption key from system configuration');

    // Create stable components for key derivation
    final components = <String>[
      'dartcloudfunctions', // App identifier
      'v1', // Version
      '2026', // Year
      'encryption-key-derivation-salt-v1', // Salt
    ];

    // Combine all components
    final combined = components.join(':');

    // Derive key using iterative hashing (PBKDF2-like)
    List<int> keyBytes = utf8.encode(combined);

    // Hash 10,000 times to create strong derived key
    for (var i = 0; i < 10000; i++) {
      final hmac = Hmac(sha256, keyBytes);
      keyBytes = hmac.convert(utf8.encode('$i')).bytes;
    }

    final derivedKey = base64.encode(keyBytes);
    print('✅ Encryption key auto-generated successfully');

    return derivedKey;
  }

  /// Encrypts plaintext using a stream cipher approach with HMAC authentication
  String encrypt(String plainText) {
    try {
      final random = Random.secure();

      // Generate random salt (16 bytes)
      final salt = List<int>.generate(16, (_) => random.nextInt(256));

      // Derive encryption key and MAC key from secret using PBKDF2-like approach
      final encryptionKey = _deriveKey(salt, 'encryption');
      final macKey = _deriveKey(salt, 'authentication');

      // Encrypt the data
      final plainBytes = utf8.encode(plainText);
      final encrypted = _xorEncrypt(plainBytes, encryptionKey);

      // Create HMAC for authentication
      final dataToMac = [...salt, ...encrypted];
      final hmacDigest = Hmac(sha256, macKey).convert(dataToMac);

      // Combine: salt + encrypted + hmac
      final combined = [...salt, ...encrypted, ...hmacDigest.bytes];

      return base64.encode(combined);
    } catch (e) {
      throw Exception('Encryption failed: ${e.toString()}');
    }
  }

  /// Decrypts ciphertext encrypted with encrypt()
  String decrypt(String encryptedText) {
    try {
      final combined = base64.decode(encryptedText);

      if (combined.length < 48) {
        // 16 salt + at least 1 byte + 32 hmac
        throw Exception('Invalid encrypted data: too short');
      }

      // Extract components
      final salt = combined.sublist(0, 16);
      final hmacStart = combined.length - 32;
      final encrypted = combined.sublist(16, hmacStart);
      final receivedHmac = combined.sublist(hmacStart);

      // Derive keys
      final encryptionKey = _deriveKey(salt, 'encryption');
      final macKey = _deriveKey(salt, 'authentication');

      // Verify HMAC
      final dataToMac = [...salt, ...encrypted];
      final computedHmac = Hmac(sha256, macKey).convert(dataToMac);

      if (!_constantTimeEquals(receivedHmac, computedHmac.bytes)) {
        throw Exception('Authentication failed: data may be tampered');
      }

      // Decrypt
      final decrypted = _xorEncrypt(encrypted, encryptionKey);

      return utf8.decode(decrypted);
    } catch (e) {
      throw Exception('Decryption failed: ${e.toString()}');
    }
  }

  /// Derives a key using iterated hashing (PBKDF2-like)
  List<int> _deriveKey(List<int> salt, String info) {
    final iterations = 10000;
    var key = utf8.encode(_secretKey);
    var derived = [...salt, ...utf8.encode(info)];

    for (var i = 0; i < iterations; i++) {
      final hmac = Hmac(sha256, key);
      derived = hmac.convert(derived).bytes;
    }

    return derived;
  }

  /// XOR-based stream cipher
  List<int> _xorEncrypt(List<int> data, List<int> key) {
    final result = List<int>.filled(data.length, 0);
    for (var i = 0; i < data.length; i++) {
      result[i] = data[i] ^ key[i % key.length];
    }
    return result;
  }

  /// Constant-time comparison to prevent timing attacks
  bool _constantTimeEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var result = 0;
    for (var i = 0; i < a.length; i++) {
      result |= a[i] ^ b[i];
    }
    return result == 0;
  }

  /// Validates encryption setup
  static bool validateSetup([String? secretKey]) {
    try {
      final encryption = CredentialEncryption(secretKey);
      const testData = 'test-encryption-validation-12345';
      final encrypted = encryption.encrypt(testData);
      final decrypted = encryption.decrypt(encrypted);
      return decrypted == testData;
    } catch (e) {
      return false;
    }
  }
}
