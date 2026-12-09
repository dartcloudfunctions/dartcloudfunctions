import 'package:dartcloudfunctions_core/entities/organization.dart';

Map<String, dynamic> serializeTenantSummary(Map<String, dynamic> map) {
  return Organization.fromJson({
    'id': map['id'],
    'name': map['name'],
    'owner_id': map['owner_id'],
    'description': map['description'],
    'website': map['website'],
    'logo_url': map['logo_url'],
    'settings': map['settings'] is Map
        ? Map<String, dynamic>.from(map['settings'] as Map)
        : const <String, dynamic>{},
    'created_at': map['created_at'],
    'updated_at': map['updated_at'],
  }).toJson();
}
