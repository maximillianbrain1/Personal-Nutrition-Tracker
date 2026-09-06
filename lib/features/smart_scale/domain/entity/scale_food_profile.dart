import 'dart:convert';

import 'package:equatable/equatable.dart';

class ScaleFoodProfile extends Equatable {
  final String name;
  final List<double> nutrientsPer100g;

  factory ScaleFoodProfile({
    required String name,
    required List<double?> nutrientsPer100g,
  }) {
    if (nutrientsPer100g.length != 11) {
      throw ArgumentError('COSORI food profiles require eleven nutrients');
    }
    final displayName = _truncateUtf8(name.trim().isEmpty ? 'Food' : name, 20);
    return ScaleFoodProfile._(
      displayName,
      nutrientsPer100g
          .map(
            (value) =>
                value == null || !value.isFinite || value < 0 ? 0.0 : value,
          )
          .toList(growable: false),
    );
  }

  const ScaleFoodProfile._(this.name, this.nutrientsPer100g);

  @override
  List<Object?> get props => [name, nutrientsPer100g];
}

String _truncateUtf8(String value, int maxBytes) {
  final output = StringBuffer();
  var length = 0;
  for (final rune in value.runes) {
    final character = String.fromCharCode(rune);
    final bytes = utf8.encode(character).length;
    if (length + bytes > maxBytes) break;
    output.write(character);
    length += bytes;
  }
  return output.isEmpty ? 'Food' : output.toString();
}
