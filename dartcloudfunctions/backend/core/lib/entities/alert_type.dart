class AlertType {
  final int id;
  final String type;
  final String? description;

  // Constructor
  AlertType({required this.id, required this.type, this.description});

  // Factory constructor to create an instance of AlertType from a map (e.g., from a database row)
  factory AlertType.fromMap(Map<String, dynamic> map) {
    return AlertType(
      id: map['id'],
      type: map['type'],
      description: map['description'],
    );
  }

  // Method to convert the AlertType instance to a map (e.g., for inserting/updating the database)
  Map<String, dynamic> toMap() {
    return {'id': id, 'type': type, 'description': description};
  }

  @override
  String toString() {
    return 'AlertType{id: $id, type: $type, description: $description}';
  }
}
