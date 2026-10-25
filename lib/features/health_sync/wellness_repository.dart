import 'dart:convert';

import 'package:logging/logging.dart';
import 'package:flutter/foundation.dart';
import 'package:opennutritracker/features/health_sync/wellness_export.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/features/health_sync/wellness_service.dart';
import 'package:synchronized/synchronized.dart';

/// One encrypted document per profile; refresh replaces days instead of adding
/// to their totals. A profile change invalidates every in-flight read.
class WellnessRepository extends ChangeNotifier {
  static DateTime Function() clock = DateTime.now;
  final HiveDBProvider db;
  final WellnessService service;
  final _lock = Lock();
  late final exporter = WellnessExport(this);
  WellnessRepository(this.db, this.service);

  String? _cachedJson;
  Map<String, dynamic>? _cachedState;
  Map<String, dynamic> get state {
    final encoded = db.wellnessBox.get('state', defaultValue: '{}')!;
    if (encoded != _cachedJson) {
      _cachedState = Map<String, dynamic>.from(jsonDecode(encoded) as Map);
      _cachedJson = encoded;
    }
    return Map<String, dynamic>.from(_cachedState!);
  }

  bool get enabled => state['enabled'] == true;
  List<Map<String, dynamic>> get days =>
      (state['days'] as List? ?? [])
          .map((day) => Map<String, dynamic>.from(day as Map))
          .toList()
        ..sort((a, b) => (b['day'] as String).compareTo(a['day'] as String));

  Future<void> setEnabled(bool value) async {
    // Capture the box before awaiting so a profile switch cannot redirect writes.
    final box = db.wellnessBox;
    final data = state;
    data['enabled'] = value;
    data['generation'] = (data['generation'] as int? ?? 0) + 1;
    await box.put('state', jsonEncode(data));
    notifyListeners();
  }

  Future<void> clear() async {
    final data = state;
    await db.wellnessBox.put(
      'state',
      jsonEncode({
        for (final key in [
          'exportDomains',
          'exportLedger',
          'exportGeneration',
          'exportedAt',
        ])
          if (data.containsKey(key)) key: data[key],
        'enabled': false,
        'generation': (data['generation'] as int? ?? 0) + 1,
      }),
    );
    notifyListeners();
  }

  Future<void> hideWeight(DateTime date) async {
    final data = state;
    final hidden = (data['hiddenWeights'] as List? ?? []).toSet();
    hidden.add('${date.year}-${date.month}-${date.day}');
    data['hiddenWeights'] = hidden.toList();
    await db.wellnessBox.put('state', jsonEncode(data));
    notifyListeners();
  }

  Future<void> setSource(String? source) async {
    final data = state;
    data['source'] = source;
    await db.wellnessBox.put('state', jsonEncode(data));
    notifyListeners();
  }

  Future<void> setStepGoal(int goal) async {
    if (goal < 100 || goal > 100000) return;
    final data = state;
    data['stepGoal'] = goal;
    await db.wellnessBox.put('state', jsonEncode(data));
    notifyListeners();
  }

  Future<void> sync({bool force = false}) => _lock.synchronized(() async {
    final profile = db.activeProfileId;
    final box = db.wellnessBox;
    final data = state;
    if (data['enabled'] != true) return;
    final generation = data['generation'];
    final now = clock();
    final previous = DateTime.tryParse(data['syncedAt'] as String? ?? '');
    if (!force &&
        previous != null &&
        previous.year == now.year &&
        previous.month == now.month &&
        previous.day == now.day &&
        data['zoneOffset'] == now.timeZoneOffset.inMinutes &&
        !now.isBefore(previous) &&
        now.difference(previous) < const Duration(minutes: 15)) {
      return;
    }
    final records = <Map<String, dynamic>>[];
    // Re-read a week on every sync to pick up late device uploads and edits.
    for (var offset = 0; offset < 31; offset++) {
      if (db.activeProfileId != profile || !box.isOpen) return;
      final latest = state;
      if (latest['enabled'] != true || latest['generation'] != generation) {
        return;
      }
      final day = DateTime(now.year, now.month, now.day - offset);
      records.add(await service.readDay(day, now));
    }
    if (db.activeProfileId != profile || !box.isOpen) return;
    final current = state;
    if (current['enabled'] != true || current['generation'] != generation) {
      return;
    }
    // Retain older history while replacing the full recent window. A read
    // with no data replaces stale values after revocation/deletion.
    final cutoff = DateTime(now.year, now.month, now.day - 30);
    final older = days.where(
      (d) => DateTime.parse(d['day'] as String).isBefore(cutoff),
    );
    final updated = state;
    updated['days'] = [...records, ...older];
    updated['syncedAt'] = now.toIso8601String();
    updated['zoneOffset'] = now.timeZoneOffset.inMinutes;
    await box.put('state', jsonEncode(updated));
    notifyListeners();
  });

  /// Explicit historical refresh, bounded to the selected chart window. Older
  /// platform data may require additional Android history permission; absent
  /// data is left absent, without inferring a zero.
  Future<void> syncHistory(DateTime selected, int count) =>
      _lock.synchronized(() async {
        if (!enabled) return;
        final profile = db.activeProfileId;
        final box = db.wellnessBox;
        final generation = state['generation'];
        final now = clock();
        bool current() =>
            profile == db.activeProfileId &&
            box.isOpen &&
            enabled &&
            state['generation'] == generation;
        final records = <Map<String, dynamic>>[];
        for (var offset = 0; offset < count.clamp(1, 31); offset++) {
          if (!current()) return;
          final day = DateTime(
            selected.year,
            selected.month,
            selected.day - offset,
          );
          if (!day.isAfter(now)) records.add(await service.readDay(day, now));
        }
        if (!current()) return;
        final replaced = records.map((r) => r['day']).toSet();
        final data = state;
        data['days'] = [
          ...records,
          ...days.where((d) => !replaced.contains(d['day'])),
        ];
        await box.put('state', jsonEncode(data));
        notifyListeners();
      });

  Future<void> syncIfDue() async {
    try {
      await sync();
      await exporter.exportNow();
    } catch (error, stack) {
      Logger(
        'WellnessRepository',
      ).warning('Health metrics sync failed', error, stack);
    }
  }
}
