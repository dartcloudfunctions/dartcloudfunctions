const dartCloudFunctionsProductKey = 'dartcloudfunctions';

const dartCloudFunctionsCheckoutMetadata = <String, String>{
  'product_key': dartCloudFunctionsProductKey,
  'product_name': 'DartCloudFunctions',
};

const _productKeyMetadataKeys = <String>[
  'product_key',
  'productKey',
  'aortem_product_key',
  'aortemProductKey',
];

const _knownProductKeys = <String>{
  dartCloudFunctionsProductKey,
  'dartcodeai',
  'dartstream',
  'intellitoggle',
  'technidox',
};

const _productKeyAliases = <String, String>{
  'dcf': dartCloudFunctionsProductKey,
};

bool isDartCloudFunctionsStripeSubscription(
  Map<String, dynamic> subscription, {
  String? tenantSubscriptionId,
  String productKey = dartCloudFunctionsProductKey,
}) {
  final normalizedProductKey = productKey.trim().toLowerCase();
  if (normalizedProductKey.isEmpty) {
    return false;
  }

  final productKeys = stripeObjectProductKeys(subscription);
  if (productKeys.isNotEmpty) {
    return productKeys.contains(normalizedProductKey);
  }

  final subscriptionId = _billingStringValue(subscription['id']);
  if (_billingHasText(tenantSubscriptionId) &&
      subscriptionId == tenantSubscriptionId!.trim()) {
    return true;
  }

  return stripeObjectHasProductKey(subscription, normalizedProductKey);
}

Set<String> stripeObjectProductKeys(Map<String, dynamic> object) {
  final keys = <String>{};
  _collectMetadataProductKeys(object, keys);
  _collectMetadataProductKeys(_billingMapValue(object['metadata']), keys);

  // Invoice metadata is often empty: Stripe keeps the subscription marker here.
  final details = _billingMapValue(object['subscription_details']);
  _collectMetadataProductKeys(_billingMapValue(details['metadata']), keys);
  final parent = _billingMapValue(object['parent']);
  final parentDetails = _billingMapValue(parent['subscription_details']);
  _collectMetadataProductKeys(
    _billingMapValue(parentDetails['metadata']),
    keys,
  );

  final lines = _billingMapValue(object['lines'])['data'];
  if (lines is List) {
    for (final line in lines) {
      final lineMap = _billingMapValue(line);
      _collectMetadataProductKeys(_billingMapValue(lineMap['metadata']), keys);
      _collectPriceOrPlanProductKeys(lineMap['price'], keys);
      _collectPriceOrPlanProductKeys(lineMap['plan'], keys);
    }
  }

  final items = _billingMapValue(object['items'])['data'];
  if (items is! List) {
    return keys;
  }

  for (final item in items) {
    final itemMap = _billingMapValue(item);
    _collectMetadataProductKeys(itemMap, keys);
    _collectMetadataProductKeys(_billingMapValue(itemMap['metadata']), keys);
    _collectPriceOrPlanProductKeys(itemMap['price'], keys);
    _collectPriceOrPlanProductKeys(itemMap['plan'], keys);
  }

  return keys;
}

/// Reject explicitly foreign events while retaining legacy unmarked events.
bool isDartCloudFunctionsBillingEvent(Map<String, dynamic> object) {
  final keys = stripeObjectProductKeys(object);
  return keys.isEmpty || keys.contains(dartCloudFunctionsProductKey);
}

void _collectPriceOrPlanProductKeys(dynamic value, Set<String> keys) {
  final object = _billingMapValue(value);
  if (object.isEmpty) {
    return;
  }

  _collectMetadataProductKeys(object, keys);
  _collectMetadataProductKeys(_billingMapValue(object['metadata']), keys);
  _collectProductKeyHints(object, keys);

  final product = _billingMapValue(object['product']);
  if (product.isEmpty) {
    return;
  }

  _collectMetadataProductKeys(product, keys);
  _collectMetadataProductKeys(_billingMapValue(product['metadata']), keys);
}

void _collectMetadataProductKeys(
  Map<String, dynamic> metadata,
  Set<String> keys,
) {
  for (final key in _productKeyMetadataKeys) {
    final value = _billingStringValue(metadata[key]);
    if (_billingHasText(value)) {
      keys.add(value!.toLowerCase());
    }
  }
}

void _collectProductKeyHints(Map<String, dynamic> object, Set<String> keys) {
  for (final key in const ['lookup_key', 'lookupKey', 'nickname']) {
    final value = _billingStringValue(object[key]);
    final productKey = _productKeyFromTextHint(value);
    if (_billingHasText(productKey)) {
      keys.add(productKey!);
    }
  }
}

String? _productKeyFromTextHint(String? value) {
  if (!_billingHasText(value)) {
    return null;
  }

  final normalized = value!.trim().toLowerCase();
  final alias = _productKeyAliases[normalized];
  if (alias != null) {
    return alias;
  }

  for (final key in _knownProductKeys) {
    if (normalized == key ||
        normalized.startsWith('${key}_') ||
        normalized.startsWith('$key-')) {
      return key;
    }
  }

  for (final entry in _productKeyAliases.entries) {
    final aliasKey = entry.key;
    if (normalized.startsWith('${aliasKey}_') ||
        normalized.startsWith('$aliasKey-')) {
      return entry.value;
    }
  }

  return null;
}

bool stripeObjectHasProductKey(
  Map<String, dynamic> object,
  String normalizedProductKey,
) {
  if (_metadataHasProductKey(object, normalizedProductKey) ||
      _metadataHasProductKey(
        _billingMapValue(object['metadata']),
        normalizedProductKey,
      )) {
    return true;
  }

  final items = _billingMapValue(object['items'])['data'];
  if (items is! List) {
    return false;
  }

  for (final item in items) {
    final itemMap = _billingMapValue(item);
    if (_metadataHasProductKey(itemMap, normalizedProductKey) ||
        _metadataHasProductKey(
          _billingMapValue(itemMap['metadata']),
          normalizedProductKey,
        )) {
      return true;
    }

    if (_stripePriceOrPlanHasProductKey(
      itemMap['price'],
      normalizedProductKey,
    )) {
      return true;
    }
    if (_stripePriceOrPlanHasProductKey(
      itemMap['plan'],
      normalizedProductKey,
    )) {
      return true;
    }
  }

  return false;
}

bool _stripePriceOrPlanHasProductKey(
  dynamic value,
  String normalizedProductKey,
) {
  final object = _billingMapValue(value);
  if (object.isEmpty) {
    return false;
  }

  if (_metadataHasProductKey(object, normalizedProductKey) ||
      _metadataHasProductKey(
        _billingMapValue(object['metadata']),
        normalizedProductKey,
      )) {
    return true;
  }

  final product = _billingMapValue(object['product']);
  return product.isNotEmpty &&
      (_metadataHasProductKey(product, normalizedProductKey) ||
          _metadataHasProductKey(
            _billingMapValue(product['metadata']),
            normalizedProductKey,
          ));
}

bool _metadataHasProductKey(
  Map<String, dynamic> metadata,
  String normalizedProductKey,
) {
  for (final key in _productKeyMetadataKeys) {
    final value = _billingStringValue(metadata[key]);
    if (value != null && value.toLowerCase() == normalizedProductKey) {
      return true;
    }
  }
  return false;
}

Map<String, dynamic> _billingMapValue(dynamic value) {
  if (value is Map<String, dynamic>) {
    return value;
  }
  if (value is Map) {
    return value.map<String, dynamic>(
      (key, entryValue) => MapEntry(key.toString(), entryValue),
    );
  }
  return const <String, dynamic>{};
}

String? _billingStringValue(dynamic value) {
  final normalized = value?.toString().trim();
  if (normalized == null || normalized.isEmpty || normalized == 'null') {
    return null;
  }
  return normalized;
}

bool _billingHasText(String? value) => value != null && value.trim().isNotEmpty;
