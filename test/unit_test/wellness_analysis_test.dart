import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/health_sync/wellness_analysis.dart';
import 'package:opennutritracker/features/health_sync/wellness_dashboard.dart';
import 'package:opennutritracker/core/domain/usecase/get_weight_log_usecase.dart';
import 'package:opennutritracker/core/domain/entity/weight_log_entity.dart';
import 'package:opennutritracker/core/data/data_source/health/health_package_service.dart';
import '../helpers/wellness_fixture.dart';

void main() {
  test('overlapping writers, duplicates, clipping and invalid steps', () {
    final records = <Map<String, dynamic>>[
      {'start': 0, 'end': 100, 'value': 100},
      {'start': 50, 'end': 150, 'value': 200},
      {'start': 50, 'end': 150, 'value': 200},
      {'start': 0, 'end': 0, 'value': 999},
      {'start': 0, 'end': 100, 'value': double.nan},
    ];
    expect(WellnessAnalysis.steps(records, 0, 150), 250);
    expect(WellnessAnalysis.steps(records, 75, 100), 50);
    expect(WellnessAnalysis.steps([], 0, 150), 0);
  });
  test('source view uses one writer and automatic uses platform total', () {
    final day = wellnessFixtureDay(DateTime(2026, 10, 25));
    day['steps'] = 9999;
    expect(healthDay(day, null)['steps'], 9999);
    expect(healthDay(day, 'phone')['steps'], 2800);
    expect(healthDay(day, 'watch')['steps'], 5600);
    expect(healthDay(day, 'missing')['steps'], isNull);
    expect(healthDay(day, 'phone')['weightKg'], isNull);
    expect(healthDay(day, 'missing')['heartRate'], isNull);
  });
  test(
    'stages override generic sleep; awake overrides all; no double count',
    () {
      final day = wellnessFixtureDay(DateTime(2026, 10, 25));
      final sleep = day['sleep'] as Map;
      expect(sleep['minutes'], 470);
      expect((sleep['stages'] as Map)['awake'], 10);
      expect((sleep['stages'] as Map)['deep'], 120);
      expect(sleep['interruptions'], 1);
      expect(sleep['score'], inInclusiveRange(0, 100));
      expect(sleep['completeness'], closeTo(.9, .0001));
    },
  );
  test(
    'no sleep means no score; unspecified sleep has missing architecture',
    () {
      expect(WellnessAnalysis.sleep([]), isEmpty);
      final sleep = WellnessAnalysis.sleep([
        {
          'start': DateTime(2026, 10, 24, 23).millisecondsSinceEpoch,
          'end': DateTime(2026, 10, 25, 7).millisecondsSinceEpoch,
          'stage': 'asleep',
        },
      ]);
      expect(sleep['depthScore'], isNull);
      expect(sleep['completeness'], lessThan(1));
    },
  );
  test('a separated nap is not added to main sleep score', () {
    final segments = <Map<String, dynamic>>[
      {'start': 0, 'end': 8 * 3600000, 'stage': 'asleep'},
      {'start': 11 * 3600000, 'end': 12 * 3600000, 'stage': 'deep'},
    ];
    expect(WellnessAnalysis.mainSleep(segments), [segments.first]);
  });
  test('pulse deduplicates timestamps and does not bridge sparse gaps', () {
    final result = WellnessAnalysis.pulse(
      [
        {'start': 0, 'value': 60}, {'start': 0, 'value': 80},
        {'start': 3600000, 'value': 100},
        {'start': 1, 'value': double.nan}, {'start': 2, 'value': 400},
        {'start': 7200000, 'value': 30}, // exclusive end
      ],
      0,
      7200000,
    );
    expect(result['count'], 2);
    expect(result['min'], 70);
    expect(result['max'], 100);
    expect(result['coverageMinutes'], 15);
    expect(result['average'], closeTo(90, .001));
  });
  test(
    'manual weights win, duplicate health days and hidden weights stay out',
    () {
      final date = DateTime(2026, 10, 25);
      final manual = [
        WeightLogEntity(date: date, weightKg: 90, note: 'Keep me'),
      ];
      final imported = [
        wellnessFixtureDay(date),
        wellnessFixtureDay(date),
        wellnessFixtureDay(DateTime(2026, 10, 24)),
      ];
      final merged = mergeHealthWeights(manual, imported, []);
      expect(merged.length, 2);
      expect(merged.first, manual.single);
      expect(merged.last.fromHealth, isTrue);
      expect(mergeHealthWeights(manual, imported, ['2026-10-24']), manual);
      expect(manual.single.note, 'Keep me');
      expect(mergeHealthWeights(manual, [], []), manual);
    },
  );
  test('own workout exports excluded across flavors and platforms', () {
    expect(
      isOwnHealthSource('com.maximillianbrain.breakscale.develop'),
      isTrue,
    );
    expect(
      isOwnHealthSource('com.opennutritracker.ont.opennutritracker'),
      isTrue,
    );
    expect(isOwnHealthSource('com.garmin.connect.mobile'), isFalse);
  });
  test('absolute timeline handles UTC offsets and day boundary clipping', () {
    final from = DateTime.parse(
      '2026-11-01T00:00:00-04:00',
    ).millisecondsSinceEpoch;
    final to = DateTime.parse(
      '2026-11-02T00:00:00-05:00',
    ).millisecondsSinceEpoch;
    final records = <Map<String, dynamic>>[
      {'start': from, 'end': to, 'stage': 'asleep', 'source': 'watch'},
    ];
    final sleep = WellnessAnalysis.sleep(
      WellnessAnalysis.timeline(records, from, to),
    );
    expect(sleep['minutes'], 25 * 60);
    final clipped = WellnessAnalysis.sleep(
      WellnessAnalysis.timeline(records, from + 3600000, to - 3600000),
    );
    expect(clipped['minutes'], 23 * 60);
  });
  test('night pulse excludes awake periods and needs enough observations', () {
    final day = wellnessFixtureDay(DateTime(2026, 10, 25));
    final night = WellnessAnalysis.nightPulse(day);
    expect(night['count'], 41);
    expect(night['average'], 55);
    final records = (day['records'] as List).cast<Map<String, dynamic>>();
    day['records'] = records.where((r) => r['kind'] != 'pulse').toList();
    expect(WellnessAnalysis.nightPulse(day), isEmpty);
  });
}
