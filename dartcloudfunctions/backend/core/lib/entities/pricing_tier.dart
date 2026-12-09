class PricingTierModel {
  final String id;
  final String name;
  final String price;
  final String? description;
  final List<String> features;

  PricingTierModel({
    required this.id,
    required this.name,
    required this.price,
    this.description,
    required this.features,
  });

  factory PricingTierModel.fromJson(Map<String, dynamic> json) {
    return PricingTierModel(
      id: json['id'],
      name: json['name'],
      price: json['price'],
      description: json['description'],
      features: List<String>.from(json['features'] ?? []),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'price': price,
        'description': description,
        'features': features,
      };
}
