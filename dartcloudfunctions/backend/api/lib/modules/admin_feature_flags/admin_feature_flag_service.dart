import 'package:dartcloudfunctions_api/modules/admin_feature_flags/admin_feature_flag_catalog.dart';
import 'package:dartcloudfunctions_api/modules/admin_feature_flags/intellitoggle_admin_client.dart';

class AdminFeatureFlagService {
  final IntelliToggleAdminClient _client;

  AdminFeatureFlagService(this._client);

  Future<Map<String, dynamic>> listFlags({String? environment}) async {
    final remote = await _client.listFlags(environment: environment);
    final remoteFlags = _extractFlags(remote);

    final flags = DcfAdminFeatureFlagCatalog.definitions.map((definition) {
      final remoteFlag = _findRemoteFlag(remoteFlags, definition.key);
      return _mergeDefinition(definition, remoteFlag);
    }).toList();

    return {
      'success': true,
      'data': flags,
      'environment': environment,
      'source': 'intellitoggle',
    };
  }

  Future<Map<String, dynamic>> getFlag(
    String flagKey, {
    String? environment,
  }) async {
    final definition = _requireDefinition(flagKey);
    try {
      final remote = await _client.getFlag(flagKey, environment: environment);
      return {
        'success': true,
        'data': _mergeDefinition(definition, _extractFlag(remote)),
      };
    } on IntelliToggleAdminClientException catch (e) {
      if (e.statusCode == 404) {
        return {'success': true, 'data': _mergeDefinition(definition, null)};
      }
      rethrow;
    }
  }

  Future<Map<String, dynamic>> updateFlag(
    String flagKey,
    Map<String, dynamic> payload, {
    String? environment,
  }) async {
    _requireDefinition(flagKey);

    final updates = <String, dynamic>{};
    for (final key in ['name', 'description', 'defaultValue', 'tags']) {
      if (payload.containsKey(key)) {
        updates[key] = payload[key];
      }
    }

    Map<String, dynamic>? updated;
    if (updates.isNotEmpty) {
      updated = await _client.updateFlag(
        flagKey,
        updates,
        environment: environment,
      );
    }

    if (payload.containsKey('enabled')) {
      updated = await _client.setFlagEnabled(
        flagKey,
        payload['enabled'] == true,
        environment: environment,
      );
    }

    return {
      'success': true,
      'data': updated == null ? null : _extractFlag(updated),
    };
  }

  Future<Map<String, dynamic>> evaluateFlag(
    String flagKey,
    Map<String, dynamic> context, {
    String? environment,
  }) async {
    _requireDefinition(flagKey);
    final result = await _client.evaluateFlag(
      flagKey,
      context,
      environment: environment,
    );
    return {'success': true, 'data': result};
  }

  Future<Map<String, dynamic>> bootstrapMissingFlags({
    String? environment,
  }) async {
    final existing = _extractFlags(
      await _client.listFlags(environment: environment),
    );
    final created = <Map<String, dynamic>>[];
    final skipped = <String>[];

    for (final definition in DcfAdminFeatureFlagCatalog.definitions) {
      if (_findRemoteFlag(existing, definition.key) != null) {
        skipped.add(definition.key);
        continue;
      }

      final createdFlag = await _client.createFlag(
        definition.toJson(),
        environment: environment,
      );
      created.add(_extractFlag(createdFlag) ?? createdFlag);
    }

    return {'success': true, 'created': created, 'skipped': skipped};
  }

  DcfAdminFeatureFlagDefinition _requireDefinition(String flagKey) {
    final definition = DcfAdminFeatureFlagCatalog.find(flagKey);
    if (definition == null) {
      throw ArgumentError.value(
        flagKey,
        'flagKey',
        'Only DartCloudFunctions-owned feature flags can be managed here.',
      );
    }
    return definition;
  }

  List<Map<String, dynamic>> _extractFlags(Map<String, dynamic> response) {
    final raw = response['flags'] ?? response['data'];
    if (raw is! List) {
      return const <Map<String, dynamic>>[];
    }
    return raw
        .whereType<Map>()
        .map(
          (item) => item.map((key, value) => MapEntry(key.toString(), value)),
        )
        .toList();
  }

  Map<String, dynamic>? _extractFlag(Map<String, dynamic> response) {
    final raw = response['data'] ?? response['flag'] ?? response;
    if (raw is Map<String, dynamic>) {
      return raw;
    }
    if (raw is Map) {
      return raw.map((key, value) => MapEntry(key.toString(), value));
    }
    return null;
  }

  Map<String, dynamic>? _findRemoteFlag(
    List<Map<String, dynamic>> flags,
    String key,
  ) {
    for (final flag in flags) {
      final remoteKey =
          flag['key']?.toString() ??
          flag['keyString']?.toString() ??
          flag['flagKey']?.toString();
      if (remoteKey == key) {
        return flag;
      }
    }
    return null;
  }

  Map<String, dynamic> _mergeDefinition(
    DcfAdminFeatureFlagDefinition definition,
    Map<String, dynamic>? remoteFlag,
  ) {
    return {
      ...definition.toJson(),
      'configured': remoteFlag != null,
      if (remoteFlag != null) 'remote': remoteFlag,
      'currentValue': remoteFlag?['defaultValue'] ?? definition.defaultValue,
      'enabled': _flagEnabled(remoteFlag),
      'updatedAt': remoteFlag?['updatedAt'] ?? remoteFlag?['updated_at'],
    };
  }

  bool _flagEnabled(Map<String, dynamic>? remoteFlag) {
    if (remoteFlag == null) {
      return false;
    }
    final status = remoteFlag['status']?.toString().toLowerCase();
    if (status != null && status.isNotEmpty) {
      return status == 'active' || status == 'enabled';
    }
    return remoteFlag['enabled'] == true;
  }
}
