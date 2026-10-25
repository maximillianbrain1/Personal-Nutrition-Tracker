import 'dart:convert';
import 'dart:io';
import 'package:health/health.dart';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_activity_entity.dart';
import 'package:opennutritracker/features/health_sync/wellness_repository.dart';
import 'package:synchronized/synchronized.dart';

/// Native writers use HealthKit sync identifiers / Health Connect client IDs.
/// Retries after process death replace the same record instead of appending.
class WellnessExport {
  static const channel = MethodChannel('com.opennutritracker/health_export');
  final WellnessRepository repository;
  final _lock = Lock();
  WellnessExport(this.repository);

  Future<bool> requestAccess(List<String> domains) async {
    if (Platform.isAndroid) {
      final health = Health();
      await health.configure();
      final types = <HealthDataType>[
        if (domains.contains('weight')) HealthDataType.WEIGHT,
        if (domains.contains('water')) HealthDataType.WATER,
        if (domains.contains('nutrition')) HealthDataType.NUTRITION,
        if (domains.contains('workout')) ...[
          HealthDataType.WORKOUT,
          HealthDataType.TOTAL_CALORIES_BURNED,
        ],
      ];
      await health.requestAuthorization(
        types,
        permissions: List.filled(types.length, HealthDataAccess.WRITE),
      );
    }
    return await channel.invokeMethod<bool>('authorize', {
          'domains': domains,
        }) ??
        false;
  }

  Future<void> setDomains(List<String> domains) async {
    final box = repository.db.wellnessBox;
    final data = repository.state;
    data['exportDomains'] = domains;
    data['exportGeneration'] = (data['exportGeneration'] as int? ?? 0) + 1;
    await box.put('state', jsonEncode(data));
  }

  List<Map<String, dynamic>> records(List<String> domains, String profile) {
    final db = repository.db;
    final rows = <Map<String, dynamic>>[];
    void add(
      String domain,
      String id,
      DateTime time,
      Map<String, dynamic> values,
    ) {
      if (!domains.contains(domain) || time.isAfter(DateTime.now())) return;
      rows.add({
        'domain': domain,
        'id': 'breakscale:$profile:$domain:$id',
        'start': time.millisecondsSinceEpoch,
        ...values,
      });
    }

    if (domains.contains('weight')) {
      for (final entry in db.weightLogBox.values) {
        if (entry.weightKg.isFinite && entry.weightKg > 0) {
          add('weight', entry.date.toIso8601String(), entry.date, {
            'value': entry.weightKg,
          });
        }
      }
    }
    if (domains.contains('water')) {
      for (final entry in db.waterIntakeBox.values) {
        if (entry.amountMl > 0) {
          add('water', entry.id, entry.dateTime, {
            'value': entry.amountMl / 1000,
          });
        }
      }
    }
    if (domains.contains('nutrition')) {
      for (final dbo in db.intakeBox.values) {
        final intake = IntakeEntity.fromIntakeDBO(dbo);
        final nutrients = intake.meal.nutriments;
        final perUnit = <String, double?>{
          'energy': nutrients.energyPerUnit,
          'protein': nutrients.proteinsPerUnit,
          'carbs': nutrients.carbohydratesPerUnit,
          'fat': nutrients.fatPerUnit,
          'fiber': nutrients.fiber100 == null
              ? null
              : nutrients.fiber100! / 100,
          'sugar': nutrients.sugars100 == null
              ? null
              : nutrients.sugars100! / 100,
          'sodium': nutrients.sodium100 == null
              ? null
              : nutrients.sodium100! / 100,
        };
        final values = <String, double>{};
        for (final entry in perUnit.entries) {
          final value = entry.value == null
              ? null
              : entry.value! * intake.amount;
          if (value != null && value.isFinite && value >= 0) {
            values[entry.key] = value;
          }
        }
        if (values.isNotEmpty) {
          add('nutrition', intake.id, intake.dateTime, values);
        }
      }
    }
    if (domains.contains('workout')) {
      for (final dbo in db.userActivityBox.values) {
        // Never echo imports back to their health store.
        if (dbo.externalId != null) continue;
        final activity = UserActivityEntity.fromUserActivityDBO(dbo);
        if (!activity.duration.isFinite ||
            activity.duration <= 0 ||
            !activity.effectiveBurnedKcal.isFinite ||
            activity.effectiveBurnedKcal < 0) {
          continue;
        }
        final end = activity.date.add(
          Duration(
            microseconds: (activity.duration * Duration.microsecondsPerMinute)
                .round(),
          ),
        );
        if (end.isAfter(DateTime.now())) continue;
        add('workout', activity.id, activity.date, {
          'end': end.millisecondsSinceEpoch,
          'value': activity.effectiveBurnedKcal,
          'activity': activity.trainingSessionId != null
              ? 'strength'
              : activity.physicalActivityEntity.type.name,
        });
      }
    }
    return rows;
  }

  Future<void> exportNow() => _lock.synchronized(() async {
    final db = repository.db;
    final profile = db.activeProfileId;
    final box = db.wellnessBox;
    final initial = repository.state;
    final generation = initial['exportGeneration'];
    final domains = (initial['exportDomains'] as List? ?? []).cast<String>();
    if (domains.isEmpty) return;
    bool current() =>
        db.activeProfileId == profile &&
        box.isOpen &&
        repository.state['exportGeneration'] == generation;
    final desired = records(domains, profile);
    final ids = desired.map((r) => r['id']).toSet();
    final ledger = Map<String, dynamic>.from(
      initial['exportLedger'] as Map? ?? {},
    );
    Future<void> save() async {
      if (!current()) return;
      final data = repository.state;
      data['exportLedger'] = ledger;
      data['exportedAt'] = DateTime.now().toIso8601String();
      await box.put('state', jsonEncode(data));
    }

    for (final id in ledger.keys.toList()) {
      if (!current()) return;
      final old = Map<String, dynamic>.from(ledger[id] as Map);
      if (domains.contains(old['domain']) && !ids.contains(id)) {
        await channel.invokeMethod<void>('delete', {
          'id': id,
          'domain': old['domain'],
        });
        ledger.remove(id);
        await save();
      }
    }
    for (final record in desired) {
      if (!current()) return;
      final id = record['id'] as String;
      final fingerprint = jsonEncode(record);
      final old = ledger[id] as Map?;
      if (old?['fingerprint'] == fingerprint) continue;
      final revision = math.max(
        DateTime.now().microsecondsSinceEpoch,
        (old?['revision'] as int? ?? 0) + 1,
      );
      const nutrients = [
        'energy',
        'protein',
        'carbs',
        'fat',
        'fiber',
        'sugar',
        'sodium',
      ];
      final previous = old == null
          ? <String, dynamic>{}
          : Map<String, dynamic>.from(
              jsonDecode(old['fingerprint'] as String) as Map,
            );
      await channel.invokeMethod<void>('upsert', {
        ...record,
        'revision': revision,
        'removedFields': nutrients
            .where(
              (field) =>
                  previous.containsKey(field) && !record.containsKey(field),
            )
            .toList(),
      });
      if (!current()) return;
      ledger[id] = {
        'domain': record['domain'],
        'fingerprint': fingerprint,
        'revision': revision,
      };
      await save();
    }
  });
}
