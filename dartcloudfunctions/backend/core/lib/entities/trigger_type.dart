import 'dart:convert';

class TriggerType {
  final String id; // ✅ Changed from int to String
  final String type;
  final String description;

  TriggerType({
    required this.id,
    required this.type,
    required this.description,
  });

  // Factory method to create a TriggerType from a Map
  factory TriggerType.fromMap(Map<String, dynamic> map) {
    return TriggerType(
      id: map['id'] as String, // ✅ Cast as String
      type: map['type'] as String,
      description: map['description'] as String,
    );
  }

  // Convert TriggerType to Map
  Map<String, dynamic> toMap() {
    return {'id': id, 'type': type, 'description': description};
  }

  String toJson() => jsonEncode(toMap());

  factory TriggerType.fromJson(String json) =>
      TriggerType.fromMap(jsonDecode(json));
}
