class EnterpriseLead {
  final String id;
  final String? firstName;
  final String? lastName;
  final String fullName;
  final String email;
  final String? phone;
  final String organization;
  final String companySize;
  final String? industry;
  final String? useCase;
  final String? timeline;
  final String? message;
  final DateTime createdAt;

  EnterpriseLead({
    required this.id,
    this.firstName,
    this.lastName,
    required this.fullName,
    required this.email,
    this.phone,
    required this.organization,
    required this.companySize,
    this.industry,
    this.useCase,
    this.timeline,
    this.message,
    required this.createdAt,
  });

  factory EnterpriseLead.fromMap(Map<String, dynamic> map) {
    final fullName = _readMapValue(map, 'full_name') ?? '';
    final derivedName = _splitName(fullName);

    return EnterpriseLead(
      id: map['id'] as String,
      firstName: _readMapValue(map, 'first_name') ?? derivedName.firstName,
      lastName: _readMapValue(map, 'last_name') ?? derivedName.lastName,
      fullName: fullName,
      email: _readMapValue(map, 'email') ?? '',
      phone: _readMapValue(map, 'phone'),
      organization: _readMapValue(map, 'organization') ?? '',
      companySize: _readMapValue(map, 'company_size') ?? '',
      industry: _readMapValue(map, 'industry'),
      useCase: _readMapValue(map, 'use_case'),
      timeline: _readMapValue(map, 'timeline'),
      message: _readMapValue(map, 'message'),
      createdAt: DateTime.parse(map['created_at'].toString()),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    if (firstName != null) 'first_name': firstName,
    if (lastName != null) 'last_name': lastName,
    'full_name': fullName,
    'email': email,
    'organization': organization,
    'company_size': companySize,
    if (industry != null) 'industry': industry,
    if (useCase != null) 'use_case': useCase,
    if (timeline != null) 'timeline': timeline,
    if (message != null) 'message': message,
    'created_at': createdAt.toIso8601String(),
    if (phone != null) 'phone': phone,
  };
}

class EnterpriseLeadSubmission {
  final String? firstName;
  final String? lastName;
  final String fullName;
  final String email;
  final String? phone;
  final String organization;
  final String companySize;
  final String? industry;
  final String? useCase;
  final String? timeline;
  final String? message;

  EnterpriseLeadSubmission({
    this.firstName,
    this.lastName,
    required this.fullName,
    required this.email,
    this.phone,
    required this.organization,
    required this.companySize,
    this.industry,
    this.useCase,
    this.timeline,
    this.message,
  });

  factory EnterpriseLeadSubmission.fromApiPayload(Map<String, dynamic> map) {
    final firstName = _readValue(map, const ['first_name']);
    final lastName = _readValue(map, const ['last_name']);
    final fullName = _joinNonEmpty([firstName, lastName]);

    return EnterpriseLeadSubmission(
      firstName: firstName,
      lastName: lastName,
      fullName: fullName,
      email: _readValue(map, const ['email']) ?? '',
      phone: null,
      organization: _readValue(map, const ['organization']) ?? '',
      companySize: _readValue(map, const ['company_size']) ?? '',
      industry: _readValue(map, const ['industry']),
      useCase: _readValue(map, const ['use_case']),
      timeline: _readValue(map, const ['timeline']),
      message: _readValue(map, const ['message']),
    );
  }

  List<String> missingRequiredFields() {
    final missing = <String>[];

    if ((firstName ?? '').isEmpty) {
      missing.add('first_name');
    }
    if ((lastName ?? '').isEmpty) {
      missing.add('last_name');
    }
    if (email.isEmpty) {
      missing.add('email');
    }
    if (organization.isEmpty) {
      missing.add('organization');
    }
    if (companySize.isEmpty) {
      missing.add('company_size');
    }

    return missing;
  }

  Map<String, dynamic> toJson() => {
    'first_name': firstName,
    'last_name': lastName,
    'full_name': fullName,
    'email': email,
    'organization': organization,
    'company_size': companySize,
    'industry': industry,
    'use_case': useCase,
    'timeline': timeline,
    'message': message,
  };
}

String? _readMapValue(Map<String, dynamic> map, String key) {
  final value = map[key];
  if (value == null) {
    return null;
  }

  final normalized = value.toString().trim();
  return normalized.isEmpty ? null : normalized;
}

String? _readValue(Map<String, dynamic> map, List<String> keys) {
  for (final key in keys) {
    final value = _readMapValue(map, key);
    if (value != null) {
      return value;
    }
  }

  return null;
}

String _joinNonEmpty(Iterable<String?> values) {
  return values
      .whereType<String>()
      .map((value) => value.trim())
      .where((value) => value.isNotEmpty)
      .join(' ');
}

_NameParts _splitName(String? rawName) {
  final fullName = rawName?.trim() ?? '';
  if (fullName.isEmpty) {
    return const _NameParts();
  }

  final parts = fullName
      .split(RegExp(r'\s+'))
      .where((part) => part.isNotEmpty)
      .toList();
  if (parts.isEmpty) {
    return const _NameParts();
  }
  if (parts.length == 1) {
    return _NameParts(firstName: parts.first);
  }

  return _NameParts(
    firstName: parts.first,
    lastName: parts.sublist(1).join(' '),
  );
}

class _NameParts {
  final String? firstName;
  final String? lastName;

  const _NameParts({this.firstName, this.lastName});
}
