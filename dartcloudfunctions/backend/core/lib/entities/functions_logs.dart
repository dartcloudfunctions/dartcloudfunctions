class FunctionLogModel {
  final String id;
  final String functionId;
  final String logs;
  final DateTime createdAt;

  FunctionLogModel({
    required this.id,
    required this.functionId,
    required this.logs,
    required this.createdAt,
  });

  factory FunctionLogModel.fromJson(Map<String, dynamic> json) {
    return FunctionLogModel(
      id: json['id'],
      functionId: json['function_id'],
      logs: json['logs'],
      createdAt: DateTime.parse(json['created_at']),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'function_id': functionId,
      'logs': logs,
      'created_at': createdAt.toIso8601String(),
    };
  }
}
