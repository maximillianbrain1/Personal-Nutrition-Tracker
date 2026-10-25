/// Validates a proposed edit and performs relative arithmetic in application code.
class AmountChange {
  final double? factor, quantity;
  final String? unit;
  const AmountChange(this.factor, this.quantity, this.unit);

  factory AmountChange.decode(Map<String, dynamic> value) {
    final factor = value['factor'];
    final quantity = value['quantity'];
    final unit = value['unit'];
    bool valid(Object? n) => n is num && n.isFinite && n > 0 && n <= 10000;
    if ((factor == null) == (quantity == null) ||
        factor != null && (!valid(factor) || unit != null) ||
        quantity != null && !valid(quantity) ||
        unit != null &&
            ![
              'g',
              'kg',
              'lb',
              'ml',
              'l',
              'oz',
              'fl.oz',
              'serving',
            ].contains(unit)) {
      throw const FormatException('Invalid amount change');
    }
    final (multiplier, normalizedUnit) = switch (unit) {
      'kg' => (1000.0, 'g'),
      'lb' => (453.59237, 'g'),
      'l' => (1000.0, 'ml'),
      _ => (1.0, unit as String?),
    };
    final normalizedQuantity = (quantity as num?)?.toDouble();
    return AmountChange(
      (factor as num?)?.toDouble(),
      normalizedQuantity == null ? null : normalizedQuantity * multiplier,
      normalizedUnit,
    );
  }

  double apply(double current) {
    final result = quantity ?? current * factor!;
    if (!result.isFinite || result <= 0 || result > 10000) {
      throw const FormatException('Invalid resulting amount');
    }
    return result;
  }
}
