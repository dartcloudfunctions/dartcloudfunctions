// ip_security_model.dart

enum IpMode { allowAll, allowListed }

class IpSecuritySettings {
  final IpMode mode;
  final List<String> allowedIps;

  IpSecuritySettings({required this.mode, required this.allowedIps});

  // Factory to create object from JSON (Frontend -> API)
  factory IpSecuritySettings.fromJson(Map<String, dynamic> json) {
    return IpSecuritySettings(
      mode: parseIpMode(json['mode']),
      allowedIps: parseAllowedIps(json['allowed_ips']),
    );
  }

  // Factory to create object from DB Row
  factory IpSecuritySettings.fromDbRow(Map<String, dynamic> row) {
    return IpSecuritySettings(
      mode: parseIpMode(row['mode']),
      allowedIps: parseAllowedIps(row['allowed_ips']),
    );
  }

  // Convert to JSON (API -> Frontend)
  Map<String, dynamic> toJson() {
    return {'mode': mode.apiValue, 'allowed_ips': allowedIps};
  }
}

IpMode parseIpMode(Object? value) {
  final normalized = value.toString().trim().toUpperCase().replaceAll(
    RegExp('[^A-Z]'),
    '',
  );

  return switch (normalized) {
    'ALLOWLISTED' => IpMode.allowListed,
    _ => IpMode.allowAll,
  };
}

List<String> parseAllowedIps(Object? value) {
  if (value == null) {
    return const [];
  }

  if (value is List) {
    return value
        .map((item) => item.toString().trim())
        .where(_isPresent)
        .toList();
  }

  final raw = value.toString().trim();
  if (raw.isEmpty || raw == '{}') {
    return const [];
  }

  final withoutBraces = raw.startsWith('{') && raw.endsWith('}')
      ? raw.substring(1, raw.length - 1)
      : raw;

  return withoutBraces
      .split(',')
      .map((item) => item.trim().replaceAll(RegExp(r'^"|"$'), ''))
      .where(_isPresent)
      .toList();
}

bool _isPresent(String value) => value.trim().isNotEmpty;

extension IpModeApiValue on IpMode {
  String get apiValue {
    return switch (this) {
      IpMode.allowAll => 'ALLOW_ALL',
      IpMode.allowListed => 'ALLOW_LISTED',
    };
  }
}
