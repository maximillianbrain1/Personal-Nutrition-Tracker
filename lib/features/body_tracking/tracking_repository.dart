import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';

/// User-entered records, independent of imported weights and water intake.
class TrackingRecord {
  static const measurements = [
    'waist',
    'arms',
    'chest',
    'hips',
    'thighs',
    'calves',
    'bodyFat',
  ];
  final String id, kind, name, unit;
  final double value;
  final DateTime date;
  const TrackingRecord({
    required this.id,
    required this.kind,
    required this.name,
    required this.unit,
    required this.value,
    required this.date,
  });
  bool get isMeasurement => kind == 'measurement';
  double get canonicalValue => unit == 'in' ? value * 2.54 : value;
  void validate() {
    if (!RegExp(r'^[A-Za-z0-9_-]{1,100}$').hasMatch(id) ||
        id.length > 100 ||
        !['measurement', 'supplement'].contains(kind) ||
        name.trim().isEmpty ||
        name.length > 80 ||
        !value.isFinite ||
        value <= 0 ||
        date.year < 1900 ||
        date.year > 2200) {
      throw const FormatException('Invalid tracking record');
    }
    if (isMeasurement) {
      if (!measurements.contains(name) ||
          (name == 'bodyFat'
              ? unit != '%' || value > 100
              : !['cm', 'in'].contains(unit) || canonicalValue > 400)) {
        throw const FormatException('Invalid measurement');
      }
    } else if (![
          'g',
          'mg',
          'mcg',
          'mL',
          'tablet',
          'capsule',
          'serving',
        ].contains(unit) ||
        value > 1000000) {
      throw const FormatException('Invalid supplement quantity');
    }
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind,
    'name': name,
    'unit': unit,
    'value': value,
    'date': date.toIso8601String(),
  };
  factory TrackingRecord.fromJson(Map<String, dynamic> json) {
    try {
      final record = TrackingRecord(
        id: json['id'] as String,
        kind: json['kind'] as String,
        name: json['name'] as String,
        unit: json['unit'] as String,
        value: (json['value'] as num).toDouble(),
        date: DateTime.parse(json['date'] as String),
      );
      record.validate();
      return record;
    } catch (_) {
      throw const FormatException('Invalid tracking record');
    }
  }
}

class TrackingRepository extends ChangeNotifier {
  final HiveDBProvider db;
  TrackingRepository(this.db) {
    db.addListener(notifyListeners);
  }
  List<TrackingRecord> get records =>
      db.trackingBox.keys
          .where((key) => !key.toString().startsWith('@'))
          .map((key) => db.trackingBox.get(key)!)
          .map(
            (value) => TrackingRecord.fromJson(
              Map<String, dynamic>.from(jsonDecode(value) as Map),
            ),
          )
          .toList()
        ..sort((a, b) => b.date.compareTo(a.date));
  Future<void> save(TrackingRecord record) async {
    record.validate();
    final box = db.trackingBox;
    await box.put(record.id, jsonEncode(record.toJson()));
    notifyListeners();
  }

  Future<void> delete(String id) async {
    await db.trackingBox.delete(id);
    notifyListeners();
  }

  String exportJson() => jsonEncode({
    'version': 1,
    'records': records.map((e) => e.toJson()).toList(),
  });

  /// Validate the entire document before one atomic box write. Existing IDs win;
  /// repeated backups never duplicate or overwrite a user's later edits.
  Future<int> importJson(String source) async {
    if (source.length > 8 * 1024 * 1024) {
      throw const FormatException('Tracking backup too large');
    }
    final payload = jsonDecode(source);
    if (payload is! Map ||
        payload['version'] != 1 ||
        payload['records'] is! List ||
        (payload['records'] as List).length > 20000) {
      throw const FormatException('Invalid tracking backup');
    }
    final parsed = (payload['records'] as List)
        .map(
          (e) => TrackingRecord.fromJson(Map<String, dynamic>.from(e as Map)),
        )
        .toList();
    if (parsed.map((e) => e.id).toSet().length != parsed.length) {
      throw const FormatException('Duplicate tracking IDs');
    }
    final box = db.trackingBox;
    final additions = {
      for (final record in parsed)
        if (!box.containsKey(record.id)) record.id: jsonEncode(record.toJson()),
    };
    await box.putAll(additions);
    notifyListeners();
    return additions.length;
  }

  @override
  void dispose() {
    db.removeListener(notifyListeners);
    super.dispose();
  }
}
