import 'dart:async';
import 'package:health/health.dart';
import 'package:hive_ce/hive.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/features/health_sync/wellness_analysis.dart';
import 'package:opennutritracker/features/health_sync/wellness_service.dart';

class WellnessTestDB extends HiveDBProvider {
  String profile = 'health-qa-a';
  late Box<String> box;
  @override
  String get activeProfileId => profile;
  @override
  Box<String> get wellnessBox => box;
  void changed() => notifyListeners();
}

class WellnessFixtureService extends WellnessService {
  WellnessFixtureService() : super(Health());
  bool fail = false;
  bool empty = false;
  bool granted = true;
  Completer<void>? barrier;
  @override
  Future<bool> requestAccess() async => granted;
  @override
  Future<Map<String, dynamic>> readDay(DateTime day, DateTime now) async {
    await barrier?.future;
    if (fail) throw StateError('Synthetic health store failure');
    if (empty) {
      return {
        'day': day.toIso8601String(),
        'unavailable': ['WEIGHT'],
      };
    }
    return wellnessFixtureDay(day);
  }
}

Map<String, dynamic> wellnessFixtureDay(DateTime day) {
  final previous = DateTime(day.year, day.month, day.day - 1, 23);
  final base = day.day % 5;
  final records = <Map<String, dynamic>>[];
  void add(
    String kind,
    DateTime start,
    DateTime end,
    num value, {
    String source = 'watch',
    String? stage,
  }) {
    records.add({
      'kind': kind,
      'start': start.millisecondsSinceEpoch,
      'end': end.millisecondsSinceEpoch,
      'value': value,
      'source': source,
      'sourceName': source == 'watch' ? 'Synthetic Watch' : 'Synthetic Phone',
      'stage': ?stage,
    });
  }

  for (var h = 7; h < 21; h++) {
    final start = DateTime(day.year, day.month, day.day, h);
    add('steps', start, start.add(const Duration(hours: 1)), 400 + base * 40);
    add(
      'steps',
      start,
      start.add(const Duration(hours: 1)),
      200,
      source: 'phone',
    );
  }
  add(
    'sleep',
    previous,
    previous.add(const Duration(hours: 8)),
    480,
    stage: 'asleep',
  );
  add(
    'sleep',
    previous,
    previous.add(const Duration(hours: 2)),
    120,
    stage: 'deep',
  );
  add(
    'sleep',
    previous.add(const Duration(hours: 2)),
    previous.add(const Duration(hours: 5)),
    180,
    stage: 'light',
  );
  add(
    'sleep',
    previous.add(const Duration(hours: 5)),
    previous.add(const Duration(hours: 7)),
    120,
    stage: 'rem',
  );
  add(
    'sleep',
    previous.add(const Duration(hours: 4)),
    previous.add(const Duration(hours: 4, minutes: 10)),
    10,
    stage: 'awake',
  );
  for (var m = 0; m < 1440; m += 10) {
    final at = day.add(Duration(minutes: m));
    add('pulse', at, at, 55 + base + (m ~/ 60 < 7 ? 0 : 20));
  }
  add('resting', day, day, 55 + base);
  add(
    'weight',
    day.add(const Duration(hours: 8)),
    day.add(const Duration(hours: 8)),
    80 + base / 10,
  );
  final timeline = WellnessAnalysis.mainSleep(
    WellnessAnalysis.timeline(
      records.where((r) => r['kind'] == 'sleep').toList(),
      previous.subtract(const Duration(hours: 11)).millisecondsSinceEpoch,
      day.add(const Duration(hours: 12)).millisecondsSinceEpoch,
    ),
  );
  final pulse = WellnessAnalysis.pulse(
    records.where((r) => r['kind'] == 'pulse').toList(),
    day.millisecondsSinceEpoch,
    DateTime(day.year, day.month, day.day + 1).millisecondsSinceEpoch,
  );
  final steps = records.where((r) => r['kind'] == 'steps').toList();
  return {
    'day': day.toIso8601String(),
    'records': records,
    'steps': WellnessAnalysis.steps(
      steps,
      day.millisecondsSinceEpoch,
      DateTime(day.year, day.month, day.day + 1).millisecondsSinceEpoch,
    ).round(),
    'stepHours': [
      for (var h = 0; h < 24; h++)
        WellnessAnalysis.steps(
          steps,
          DateTime(day.year, day.month, day.day, h).millisecondsSinceEpoch,
          DateTime(day.year, day.month, day.day, h + 1).millisecondsSinceEpoch,
        ),
    ],
    'timeline': timeline,
    'napMinutes': 0,
    'sleep': WellnessAnalysis.sleep(timeline),
    'heartRate': pulse['average'],
    'pulse': pulse,
    'restingHeartRate': 55 + base,
    'weightKg': 80 + base / 10,
    'sources': ['Synthetic Watch', 'Synthetic Phone'],
  };
}
